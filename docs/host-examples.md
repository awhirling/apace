# Apace 0 · Host interface cases

Two tests for the [host](host.md). The reversal image returns bytes directly. The writer asks a stream to accept them and must remember how much the stream actually accepted.

## One exchange

Start with the [installed reversal program](installer-examples.md#plan-the-installation) under the simulated project's first trust revision. Supply permission for one isolated call. Assume a conforming x86-64 model host with no effect slots. These handles stand for the exact local installation, use and plan.

```text
inspect(reverse, isolated, model)     → exchange/0, input 2, output 2, workspace 60, stack 16
prepare(reverse, 1, isolated, model)  → call7
exchange(call7, [97, 98])             → returned(0, [98, 97])
exchange(call7, [97, 98])             → refused(already_consumed)
```

For the first call, check the [complete image](fixtures/reverse.apx.hex) and begin at text offset 485, file offset 549. Use a fresh workspace below 2³². Put `61 62 00 00` at offset 24 and the little-endian word 2 at 28. Reserve the host return and one nested return. On normal return read status at 32, the output array at 36 and count at 40. Deliver only `62 61`. Keep this result while running a fresh invocation with `xy`. The first answer must still be `ba`.

| Variation | Expected observation |
|---|---|
| Only eight stack bytes available | Refuse admission under this plan, even for the empty input. The selected image declares 16. |
| Submit `abc` | Refuse the input window before entering. Never run a two-byte prefix. |
| Remove and reinstall the same bytes after preparation | Refuse the stale generation. A fresh preparation can use the new installation. |
| [Withdraw the builder](release-examples.md#withdraw-the-builder) between preparation and admission | Refuse the stale decision and recheck. The installation still exists. |
| Removal follows admission | Finish the admitted call on its held bytes. Refuse new calls through the removed installation. |
| Test the return adapter with status 69 and count 1 | A normal one-byte result with status 69. |
| Test the return adapter with status 256 or count 3 | Host failure. Publish nothing, even if the low byte or padded storage would fit. |
| Request a writer from the exchange image | Unsupported interface. No service entries or grants. |

For the [three diagnostic edits](apx-examples.md#cases-for-a-reader-and-checker), first require an identity mismatch against the installed image. Only then try the changed bytes under separate identities in an isolated model. Changing capacity at file byte 36 admits `abc` to the entry check, which reports `outside_domain`. Changing byte 104 triggers fault 71 on `ab`. Changing byte 689 triggers fault 69 on `ab`. None returns a prefix.

## One deployed writer

Use the [two-place inbox](environment-examples.md#a-partial-response-and-a-concurrent-edit) with two already admitted six-byte lines. Bind one exclusive stream. This fragment gives the logical types at the boundary. The fixed six-byte message specializes the more general slice example. The labels stand for checked definitions and layouts.

```lisp
(instance writer
  (inbox (array u8 6) 2)
  (state u32 (u32 0))
  (turn flush_reply)
  (site suffix (slot 0) (write 6) (saved u32) (resume advance_reply))
  (commit commit_reply))
```

Use the [turn and resume](effect-examples.md#sending-a-partial-reply) and [commit](concurrency-examples.md#a-writer-with-two-inbox-places) contracts. At cursor 3 in the first line the only request is the suffix `12\n`. Save cursor 3. A reply advancing one byte returns cursor 4 and status `advanced`. Commit keeps the head and requests another turn. At the end of a line commit removes the head and resets the cursor.

The two immutable payloads take two eight-byte blocks. The provider uses the head block through settlement. Transfer the existing blocks. Copying both while retaining the originals would need 32 payload bytes at peak. Budget separately for code, frames, envelopes, state, saved data, the reserved completion place and scheduler. Give the stream a [confirmed-byte quota](resource-examples.md#a-live-quota) of 12 across both generations. No other client spends from it in this test.

### The point where replacement becomes safe

The first line is `ok=12\n`, the second `ok=13\n`. Submit from owner 1. Request a pause during the first submission. Each row shows the state **after** the event. The quota columns count bytes.

| Event | Owner | Head and cursor | Spent | Held | What can happen next |
|---|---:|---|---:|---:|---|
| Offer `ok=12\n` | 1 | First, 0 | 0 | 6 | Wait for this operation. |
| Pause, attempt transfer | 1 | First, 0 | 0 | 6 | Refuse transfer. A timeout changes nothing. |
| Confirm 3, repeat the notification | 1 | First, 0 | 3 | 0 | Only the original resume can run. Transfer still waits. |
| Resume and commit | 1 | First, 3 | 3 | 0 | Paused between turns. |
| Transfer | 2 | First, 3 | 3 | 0 | Invalidate old claims. Keep both lines. |
| Offer `12\n`, receive an old notification | 2 | First, 3 | 3 | 3 | Ignore it. The new submission remains pending. |
| Settle as blocked and commit | 2 | First, 3 | 3 | 0 | Wait for fresh readiness. |
| Observe readiness, offer `12\n` | 2 | First, 3 | 3 | 3 | Wait for this operation. |
| Confirm 3 and commit | 2 | Second, 0 | 6 | 0 | First head released. |
| Offer second line, confirm 6 and commit | 2 | Empty, 0 | 12 | 0 | No unfinished work. |

The stream has accepted exactly `ok=12\nok=13\n`. Inspecting the host immediately after the first confirmation should distinguish an outstanding commit from a pending provider.

```lisp
(instance writer (owner 1) (admission closed)
  (head first_line) (cursor 0)
  (completion recorded (advanced 3))
  (quota (spent 3) (held 0))
  (replace waiting_for_commit))
```

### Change one event

- **Four bytes reported for three offered.** With the current ticket, quarantine the operation. Preserve cursor 3, three spent bytes, three held bytes and the backing. Neither a later valid notification nor a timeout repairs the invalid answer. With a stale ticket ignore the notification before reading its payload.
- **Revoke the write grant.** Before submission settle as `denied` without contacting the provider. After submission accept a valid completion for that operation. The next attempt cannot reach the stream. Neither case can invent `closed`.
- **Ask for an eight-byte slot.** A six-byte grant cannot cover it. Refuse even with three bytes left. Keep the old owner and its cursor. An authorized reopen can resume the old writer.
- **Replace during a readiness wait.** Preserve the wait. A signal for the old owner or a previous attempt cannot wake the transferred instance. A signal for the current wait can race with commit without being lost.
- **Pause during the last write.** Its successful commit empties the inbox. The paused, idle instance can still transfer. There is no need to deliver a dummy message.

## Run the writer model

With [apace-author built](../apps/author/readme.md#build), run the [fixture checks](fixtures/host/check.py) from the repository root.

```sh
python3 docs/fixtures/host/check.py
```

The [Apace model](fixtures/host/writer.apace) uses ordinary stream functions. Build it with compiler C. It starts with the two lines already admitted, a valid six-byte binding and one possible transfer. Each test supplies up to 128 ASCII events. The alphabet is private to this fixture.

| Input | Model action |
|---|---|
| `S`, `K` | Start an attempt, or run the recorded resume and commit. |
| `0` through `9`, `B`, `C` | Report progress, blocked or closed on the current attempt. Zero or excess progress is impossible. |
| `G`, `T` | Deliver an invalid count from the previous generation or ticket. Ignore it. |
| `N`, `g`, `t` | Signal current readiness, an old generation or an old wait. |
| `P`, `H`, `U`, `O` | Pause, try to transfer with a six-byte or eight-byte requirement, or cancel the pause. |
| `V`, `?` | Revoke the write grant, or let a timeout pass. |

The output has six characters followed by the exact confirmed prefix. Read the characters as owner, pause flag, phase, number of finished lines, committed cursor and outstanding quota hold. The phase is ready `R`, pending `P`, recorded answer `A/B/C/D` for advanced, blocked, closed or denied, waiting for readiness `W`, failed `F`, quarantined `Q` or empty `E`.

```text
SPH           1PP006       pending, cannot transfer
SP3H          1PA000ok=    confirmed, still cannot transfer
SPH33HKH      2-R030ok=    committed once and transferred
S3KS4K3KS     1-Q033ok=    invalid progress, no retry
```

The special input `*` checks all 32 positive partitions of each six-byte line, pairing them in 1,024 ways. Before each advance insert a blocked attempt, duplicate notifications and a readiness signal before or after commit. For every possible advancing submission, request one transfer during that submission. Try again after confirmation and after commit. Across **7,168 schedules**, require owner 2, an empty inbox, zero cursor and hold, and all twelve accepted bytes in order.

During design, a separate trace generator exercised the same schedule count and 120 combinations of cursor, generation and reported progress. A temporary x86-64 emulator ran all 65,793 exchange inputs and the diagnostic edits. The checked-in script runs the writer model only. It assumes a running host and faithful model inputs. The [APX 1 cases](service-image-examples.md) exercise the writer's image separately. Native isolation, actual callback races and recovery across host loss still need implementation and testing.
