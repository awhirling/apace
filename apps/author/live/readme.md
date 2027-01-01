# Reload a running program

Build [apace-author](../readme.md#build) and start a copy of the [counter](counter.apace) from the repository root. Use trusted local source. Saving an edit can run native code inside the host process.

```sh
work=$(mktemp -d)
cp apps/author/live/counter.apace "$work/counter.apace"
echo "$work/counter.apace"
apps/author/apace-author run --watch "$work/counter.apace"
```

Press Return twice. The counter prints `1` and `2`. Open the printed path in an editor. In the function labeled `step`, change `(body (u32 1))` to `(body (u32 2))` and save. When you see `Reload ready.`, press Return again. The counter prints `4`.

Try saving a syntax error. The next Return still adds two. Fix the error and save again to try another reload. Enter `0` to reset the counter or press Control-D on an empty line to quit.

For a fixed build, omit `--watch`. This example prints `1`, `2`, `0` and `1` on separate lines.

```sh
printf 'a\nb\n0\nc\n' | apps/author/apace-author run apps/author/live/counter.apace
```

## Try a state migration

Start a fresh copy of the counter with `--watch` as above. Press Return twice to reach `2`. In another terminal, copy [the second version](counter-v2.apace) over the path printed by `echo`.

```sh
cp apps/author/live/counter-v2.apace /path/to/your/counter.apace
```

The old record held just a count. The new record stores an increment and a running total. The host checks the migration contract and prepares a new record with increment `2` and total `2`. After `Reload ready.`, press Return twice. You should see `4` and `6`. Starting the second version on its own uses `init` and counts by one.

## Write a stateful program

Use one file with a record labeled `state` and three ordinary functions. The host supplies the `run` export. Leave the functions private with `(export)`. Use [init](../readme.md#try-an-edit) once to give a new draft permanent IDs. Edit that saved source on subsequent runs.

| Function | Inputs | Result |
|---|---|---|
| `init` | None | The initial `$state`, once per session |
| `valid` | `s $state` | A `bool` saying whether this program accepts the state |
| `update` | `s $state`, `event (view u8)` | `(pair $state (pair (array u8 4096) u32))` containing the next state, output bytes and output length |

The host checks `valid` at startup, on the proposed state before a reload and on every proposed successor. Keep the meaning of each saved field stable. To convert seconds to milliseconds, for example, give the new record a fresh ID and write a migration even if both values fit in a `u32`.

- The record holds up to 64 fields totaling at most 2,048 bytes. Each `u32` takes four bytes, each `u8` or `bool` one, and each nonempty fixed byte array its declared length.
- One input line is one event. The view excludes the final LF and includes any other bytes. An empty line is valid. EOF delivers a final nonempty line. A line over 4,096 bytes stops the session.
- The program chooses exactly which bytes to print, including any newline. Output can be empty. Build errors and reload notices go to stderr.
- Use `apace-author run FILE < /dev/null` to build and check initialization without sending an event. Ordinary `check` and `build` expect a complete stream program with its own `run` export.

## Change the state record

1. Keep the old record's ID, field names, order and types. Rename its label, for example to `previous_state`.
2. Add a new record labeled `state` with a fresh ID. Update `init`, `valid` and `update` to use it, keeping their function IDs.
3. Add one private function labeled `migrate`. It takes the previous record and returns the new one. Use `require` to specify which values can transfer and `ensure` to state what the conversion must preserve.

The [second counter](counter-v2.apace) uses this function, shown here with draft names.

```lisp
(fn migrate (export)
  (contract (in (old $previous_state)) (out $state)
    (require (le (field old count) (u32 999999999)))
    (ensure (and (eq (field result total) (field old count))
                 (eq (field result increment) (u32 2)))))
  (body (make $state (increment (u32 2)) (total (field old count)))))
```

The host matches the input by record ID and shape against the **running** version. It needs a direct conversion from that version, even if you saved other versions in between. Going back to an older layout also requires a conversion in that direction.

Before converting anything, the host runs [`prove`](../../../verification/scalar/readme.md#check-structured-values) on `migrate` in the assembled program. The proof covers every input admitted by `require`. An `(ensure true)` guarantee only checks that the function runs safely. Spell out the values that matter. A counterexample, an unsupported proof or a timeout after 30 seconds leaves the current program running.

The actual state must also satisfy `require`. The host runs the conversion on a copy and checks the result with the new `valid` function. A fresh start uses `init`. Reloading the same record ID and shape skips migration, so you can keep `migrate` in the source while editing the new version.

## Reload a writer

[The writer](writer.apace) starts at 7. Each input is one digit to add. It numbers the replies starting at 41 and sends at most three bytes per write.

```sh
work=$(mktemp -d)
cp apps/author/live/writer.apace "$work/writer.apace"
echo "$work/writer.apace"
apps/author/apace-author run --watch "$work/writer.apace"
```

Enter `5` and then `2` on separate lines. You should see `41=12` and `42=14`. Change the body of `factor` from `(u32 1)` to `(u32 2)` and save. After `Reload ready.`, enter `2` again. The new calculation gives `43=18`.

The [handover test](../tests/effects.draft) fills a pipe so it can save the edit while the first write is still pending. Both lines have already been accepted. The old code confirms `41=` and commits a cursor of three. The replacement sends the suffix `12\n`, then the queued `42=14\n`. Only the next input uses the new factor.

### Choose how much to write

The [default writer](defaults.draft) offers the entire unsent suffix. To control the size, define all three functions below with `(export)` and keep their IDs across edits. Changing between the default and a custom writer requires a fresh session.

| Function | Inputs | Result |
|---|---|---|
| `write_turn` | `message (view u8)`, `sent u32` | `(pair u32 u32)` with start and count |
| `write_resume` | `saved u32`, `outcome (pair u8 u32)` | `(pair u32 u8)` with the updated cursor and status |
| `write_commit` | `size u32`, `before u32`, `answer (pair u32 u8)` | `(pair u32 u8)` with the next cursor and disposition |

The host owns stdout. A positive count asks it to write from the original reply at `sent`. The start must equal `sent` and the count must fit the remaining bytes. An empty reply uses `(0, 0)` and goes straight to commit with status 0.

For an issued write, the host saves `sent`. Resume adds the confirmed count to that saved cursor and returns the status unchanged. Commit receives the full reply length, the cursor before the write and the checked result. The host enforces the [writer transitions](../../../docs/service-image.md#interpreting-a-return).

| Status | Confirmed count | Required commit |
|---|---|---|
| 0 idle or 1 advanced to the end | Zero for idle, otherwise 1 through the offered count | Reset to zero and complete (0) |
| 1 advanced partway | 1 through the offered count | Keep the updated cursor and try again (1) |
| 2 blocked | Zero | Keep the cursor and wait for space (1) |
| 3 closed or 4 denied before submission | Zero | Keep the cursor and fail (2) |

## When a change takes effect

The [host](host.draft) watches one regular file. It checks for edits before accepting input, between writes and about every 200 ms while waiting. The [builder](build.draft) compiles a private copy with the record codecs and a [stream adapter](adapter.draft). Building can delay the next turn.

On Apple silicon and Linux x86-64, the host keeps the running [native image](../../../compiler/live/readme.md) in memory while it prepares the new one. It calls each program function directly, with fresh temporary storage. No per-line executable or temporary input file is needed. The host releases the old image after a successful switch and discards rejected candidates.

The host can accept two complete lines from one input block. It runs `update` in order and saves the exact output of each successful update. A migration sees the state after those updates. Input beyond those two lines waits for admission. A reload preserves the accepted replies in order, even if the new calculation would produce different bytes.

A replacement must accept the proposed state and return it unchanged on validation. Before switching, the host tries the next update and first write request, or just the next request for an existing reply. If that trial fails or another save supersedes it, the current version keeps the original state and work. A failed active update leaves state unchanged. Watch mode reports it and continues. A fixed run exits with an error.

- **Write pending.** A build can prepare while a write is outstanding. The code that issued it must resume and commit before a switch. Waiting longer never permits a second submission.
- **Waiting for output.** The stream reported that it accepted nothing. After commit a replacement can take over. It must still wait for the stream to become writable.
- **Reloaded.** The new code owns the current state and any remaining output. A partial reply continues at the last committed cursor.

Each pure call into the image has a five-second limit. The external write can wait indefinitely. If a write closes, its outcome is uncertain, or resume or commit fails, the host reports the confirmed byte count for that reply and stops without retrying. State and queued replies last only until the host exits.

## Host and image protocol

The host sends an empty input for initialization or a 2,048-byte state for validation. A state followed by byte `1` requests migration from the previous layout. A state followed by byte `0` and the event requests an update, including when the event is empty. A successful call returns the state followed by any output.

The generated code packs fields in declaration order, writes `u32` in little-endian order and represents booleans with 0 or 1. It fills the remaining state bytes with zeros. This format is private to the session.

For [writer calls](effects.draft), byte 2,048 selects the turn (2) or resume and commit (3). The first two words carry the saved cursor and progress. Byte 8 carries the status. The trailing bytes give the message to the turn and its length to commit. The response is exactly two words.

The host starts one [output provider](write.draft) for the session. Only one request can be outstanding. The host sends a two-byte count and the exact bytes to write over a private pipe. The provider returns a four-byte sequence number, one status byte and a two-byte count over a second pipe. The host checks the sequence and the outcome against the current offer before resuming. Closing the request pipe ends the provider. The program uses ordinary Apace functions for this single stream. General [effect syntax](../../../docs/effects.md) and [APX service images](../../../docs/service-image.md) remain proposals.
