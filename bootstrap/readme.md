# Template expander

To recover both tools on Linux x86-64, start with the [revision 0 development seed](seed/0/readme.md) and its [rebuild instructions](seed/0/rebuild.md). The [planner](planner.md) translates canonical Apace source into a plan. This page covers the second step.

[expander.apace](expander.apace) implements the [template expander](../docs/bootstrap-plan.md#expansion) in [revision 0](../docs/bootstrap-profile.md). Its `run` entry takes one canonical plan and returns a complete [Linux x86-64 ELF executable](../docs/bootstrap-target.md).

Use the [bounded entry](../docs/bootstrap.md#a-bounded-host-interface) with 50,331,648 input bytes and 16,777,216 output bytes. Only the used prefix counts. Success returns status 0 and exactly `F` binary bytes. Plan rejection returns status 1 and length zero, even if a later branch fails after earlier rows have been encoded. Discard any partial transfer on host failure.

These checks establish the plan's structure. They cannot establish source correspondence or prove that every path to a write checked the right index and array. A successful report alone cannot authorize execution.

## Reading the source

The input stays in `expand`. Each call to `decode_line` receives a 64-byte window through the first LF with zeroes in unused positions. Even with five ten-digit fields the revision 0 header takes only 62 bytes including LF. Missing LF is an error even at the end of the used prefix.

`decode_line` returns the consumed length, operation number and six operand slots. Zero length means invalid. The reader, sizing and validation helpers share these internal numbers.

| Numbers | Names in order |
|---|---|
| 1–4 | `r inc jump call` |
| 5–10 | `set guard ifz ifnz not check` |
| 11–16 | `write8 write32 copy fill8 fill32 head` |
| 17–22 | `eq le gt add32 sub32 mul32` |
| 23–28 | `add8 sub8 mul8 at8 at32 plan` |

`scan` carries the offset table, input position, image cursor, whether the next row begins a function and whether the previous row was a `guard` with status 69. The cursor starts at 321 and always reserves the final 149 adapter bytes. Each one-byte `r` needs its own preceding 14-byte guard. Every other row costs at least five bytes. This bounds the table at `floor((16777216 − 470) / 5) = 3355349` words.

### Checking operands

During sizing, `row_width` checks guard statuses and `operands_fit` checks the slots required by each operation. A scalar occupies four aligned bytes. A write supplies only its base and two scalar slots, so its aligned base can equal `W`. A fill or indexed read supplies a count, so its entire array must fit.

`span_fits` checks the base before subtracting it from `W`. Both endpoints of the available range are four-byte aligned, so fitting the raw byte count also fits its padding. For words, reject counts above 67,108,864 before multiplying by four. A copy requires a positive count, two valid spans and a distance between their bases of at least the byte length.

### Resolving branches

`walk` rereads the immutable rows after sizing. At each function start it finds the next marked row or the end of the table. Each search starts after the preceding search, so the total work stays linear. A local branch must target a row in `[begin, limit)`. A call must target a marked row strictly before `begin`. The adapter calls `J` from after all functions. Check the row count before any target lookup and strip the start marker with `offset_of` before computing a distance.

`resolve` returns `(valid, (first displacement, second displacement))`. It handles the adapter call, explicit branches and the fixed fault exits in row templates. Byte arithmetic has two overflow branches. Unused words are zero. A zero displacement can also be valid. Check the flag before using the words.

`displacement` computes the target file offset minus the offset immediately after the four-byte field. Both offsets lie within the 16 MiB image limit, so the difference always fits a signed 32-bit field. For a backward distance `d`, the unsigned encoding is `4294967295 − (d − 1)`.

## ELF emission

The second pass keeps the image private in `walk`. Its remaining state is the input position, current function's row interval and next file offset. Start with a zero-filled image and take exactly `rows + 2` steps.

| Step | File interval | Contents |
|---|---|---|
| 0 | `[0, 321)` | ELF and program headers, exit routine at 232, eight fault entries at 241 through 311 |
| `row + 1` | Recorded start through the byte before the next row or `A` | One [instruction template](../docs/bootstrap-emitter.md#instruction-templates) with its operands and displacements |
| `rows + 1` | `[A, F)` | 149-byte stream adapter with a call to row `J` |

`word_bytes` uses `take_octet` four times and returns the bytes in little-endian order. Each template uses a [chain of staged writes](../docs/bootstrap-emitter.md#staged-writes) on `(first walk)`. Constant zero bytes in the prefix and adapter retain their initialized value. A padded `fill8` emits a store that clears the last destination word before filling the live bytes.

Before a row commits, its cursor must match the recorded start and its own encoded width must reach the next recorded offset. The adapter requires exact input consumption and cursor `A`. Its call starts at `A + 65` and uses a displacement relative to `A + 70`. Finish publishes the image only at `F = A + 149`.

## Checks

Decode each two-digit hex token as one byte and compare the entire result, including the last instruction. The executable stream has no trailing newline.

| Input | Expected image | Rows | Bytes | Coverage |
|---|---|---:|---:|---|
| [Reversal](../docs/fixtures/reverse.plan) | [reverse.hex](../docs/fixtures/reverse.hex) | 73 | 1,741 | Existing independent byte target, entry at row 27 |
| [Staged writes](../docs/fixtures/staged.plan) | [staged.hex](fixtures/staged.hex) | 47 | 1,290 | Loop back edge and repeated writes |
| [Widths](fixtures/widths.plan) | [widths.hex](fixtures/widths.hex) | 43 | 1,275 | All 27 operations, both copy widths and all byte-fill padding cases |
| [Branches](fixtures/branches.plan) | [branches.hex](fixtures/branches.hex) | 22 | 680 | Three functions and forward, backward and zero displacements |

The earlier `*.size.hex` fixtures remain useful for inspecting the sizing pass. They contain the eight little-endian words `N M W B J rows A F` followed by one offset per row, with bit 24 marking function starts. The entry now returns only the ELF image on success.

For rejection tests, make one change at a time. Remove the final LF, double a space, change version `0` to `00`, replace `4294967295` with `4294967296`, give `copy` a zero count, or change the last guard status to 68. In the reversal header also test `W = 59`, `B = 25` and `J = 28` separately. Every case must return status 1 with no output.

To check failure after the output buffer is almost complete, change reversal row 70 to `ifnz 44 73`. The target is outside the table. Require an empty prefix even though rows 0 through 69 have been encoded. To check stream failures, let the host accept seven bytes and then report zero progress. Expect status 65 and discard the seven bytes.

### Branches and operands

The [three-function plan](fixtures/branches.plan) starts functions at rows 0, 4 and 9. Read the four bytes immediately before each listed end offset as a signed little-endian word. Adding that value to the end offset must reach the target.

| Site | After field | Target | Displacement |
|---|---:|---:|---:|
| Row 6, `call 0` | 389 | 321 | −68 |
| Row 11, `call 0` | 433 | 321 | −112 |
| Row 12, `call 4` | 438 | 360 | −78 |
| Row 13, `ifz 24 9` | 452 | 404 | −48 |
| Row 14, `ifnz 24 16` | 466 | 471 | 5 |
| Row 15, `jump 14` | 471 | 452 | −19 |
| Row 16, `head 12 24 18` | 491 | 496 | 5 |
| Row 17, `jump 18` | 496 | 496 | 0 |
| Adapter, `call 9` | 601 | 404 | −197 |

Replace one row at a time. Each rejected plan must return status 1 and an empty prefix.

| Plan and row | Accept | Reject |
|---|---|---|
| Branches 6 | `call 0` | `call 3`, `call 4`, `call 9` |
| Branches 6 | `jump 4`, `jump 8` | `jump 3`, `jump 9` |
| Branches 16 | `head 12 24 18` | `head 12 24 8`, `head 12 24 22`, `head 12 24 4294967295` |
| Widths 9 | `copy 16 24 2`, `copy 24 16 2` | `copy 16 20 2`, `copy 20 16 2`, `copy 0 64 2` |
| Widths 26 | `fill8 16 3 64` | `fill8 16 5 64` |
| Widths 27 | `fill32 16 0 68` | `fill32 16 1073741824 0` |
| Widths 29 | `at32 68 20 0 24` | `at32 56 20 3 66` |
| Widths 31 | `write8 16 20 68` | `write8 16 21 48`, `write8 16 20 69` |

### Capacity

For an exact image limit test, start with `plan 0 0 0 12 0 0`. Append 453,424 rows of `add8 0 0 0`, three of `inc 0`, five of `jump 0`, then `guard 0 69` and `r`. Terminate every line with LF. Expect `F = 16777216`. Replacing one jump with an increment must reject the plan. These are layout tests only.

To stress the offset table, use the same header and ending with 3,355,346 copies of `jump 3355346` between them. Expect 3,355,348 rows and `F = 16777215`. One more jump must fail. This is the largest possible row count because at least one guard and return pair costs five bytes more than two jumps.

## Provisional measurements

A temporary implementation of the [emitter rules](../docs/bootstrap-emitter.md) reproduced both saved source-to-plan fixtures and built this expander. Under x86-64 emulation with modeled Linux calls, its four outputs matched a separate template encoder. Reversal also matched the existing image. The other three hex fixtures record the resulting bytes for future regression checks. The emitted reversal and staged programs passed all 65,793 and 512 admitted streams respectively.

The expander produced its own provisional image from its plan. Running that output on the same plan reproduced all 92,768 bytes again. A separate ELF parser checked the headers, segment permissions and entry points of all five images. See the [planner checks](planner.md#checks) for the source-to-image experiment and the [development seed checks](seed/0/readme.md#what-was-checked) for the Linux rebuild.

| Item | Count |
|---|---:|
| Canonical source | 42,545 bytes |
| Maximum open lists | 184 |
| Plan | 5,759 rows, 120,776 bytes |
| Requirement and guarantee rows, including guards and excluding returns | 179 |
| Function bodies including checks and returns | 92,298 bytes |
| Fixed prefix and adapter | 470 bytes |
| Complete expander image | 92,768 bytes |
| Writable frames including scratch | 97,309,584 bytes |

The provisional header is `plan 0 50331648 16777216 97309584 812 1433`. Row ranges below include both endpoints. The function sizes include the checks.

| Function | Rows | Code bytes | Frame bytes |
|---|---:|---:|---:|
| `operation` | 0–442 | 6,725 | 108 |
| `arity` | 443–478 | 486 | 16 |
| `digit_value` | 479–534 | 746 | 16 |
| `shift_bit` | 535–551 | 252 | 24 |
| `padding` | 552–585 | 408 | 32 |
| `frame_fits` | 586–649 | 967 | 44 |
| `row_width` | 650–766 | 1,540 | 28 |
| `decode_line` | 767–930 | 2,432 | 224 |
| `span_fits` | 931–963 | 564 | 28 |
| `operands_fit` | 964–1,147 | 2,419 | 40 |
| `offset_of` | 1,148–1,161 | 204 | 16 |
| `displacement` | 1,162–1,189 | 505 | 32 |
| `target_row` | 1,190–1,220 | 436 | 28 |
| `resolve` | 1,221–1,371 | 2,155 | 64 |
| `take_octet` | 1,372–1,397 | 336 | 52 |
| `word_bytes` | 1,398–1,432 | 458 | 60 |
| `expand` | 1,433–5,758 | 71,665 | 97,308,772 |

No loop copies the full input, table or output per iteration. A successful run copies 13,421,396 bytes once when leaving `scan` and 16,777,216 bytes once when returning the image from `walk`. A failure inside `scan` also copies the table on exit. These counts exclude initialization.

## Building the development tools

[Build instructions](../readme.md#build-the-tools) start from an empty private directory. The [startup adapter](start.c) handles the gap between a stream compiler, which only reads stdin and writes stdout, and the first program that can open files and launch children. It does not need a checked-in copy of the new tools.

On Linux, the adapter checks the frozen seed, reproduces the planner and the first B images, and runs [the capacity adjustment](bridge.apace) on B’s pinned source. The offsets in that program apply to this exact revision of B. The bridge source and image must match their digests. On Apple silicon, the adapter checks a cross-compiled C object before linking it. A trusted C2 supplied by the caller can start either route.

1. [Join formatted lines](normalize.apace) into compiler records, sort them by ID and rebuild C. Each definition must have a unique ID. The first native image must match its pin. The next build must reproduce it byte for byte.
2. Compile the [process assembler](../compiler/process/assemble.apace) and use it to produce the process compiler. Check its output against the expected native image before running it.
3. Compile the reader and byte expander directly from their formatted sources. Expand the [request encoder](request.apace) and compile it to assign IDs to the [setup program](setup.draft), the first process program. Its host object uses the same adapter as ordinary process programs.
4. Setup reads [the command list](commands). Each line names a group, an executable and the source files to combine in order. The [builder](build.draft) checks each draft for reserved names, appends the command helpers and process library, expands byte literals and `let*`, resolves bindings and compiles and links the result in a private directory. The seed group is enough to run the independent [Linux rebuild](../compiler/readme.md#rebuild-from-source). The full setup also builds test commands and installers.

Use [the full compiler checks](../compiler/c/readme.md) for a compiler change. The startup checks alone do not exercise diagnostics, conformance or the executable examples. Keep issued tasks outside any installation you plan to replace.

### Definition IDs in command builds

For named definitions in [development commands](commands) and [applications](../apps/programs), the builder assigns IDs from the command name, definition kind and label. Moving a helper, inserting a definition or changing a body leaves existing IDs intact. The same helper included in two commands has a separate generated ID in each. Explicit IDs always carry through. The reader rejects duplicate IDs.

After building the author, [look up and edit a command](../apps/author/readme.md#edit-a-build-target) from the checkout root.

```sh
apps/author/apace-author targets apps/author/tasks.draft
apps/author/apace-author list --target apace-tasks
```

To preserve a helper across a rename, copy its full ID from the listing into its defining draft. Write `(fn @ID (label new_name) ...)` and update calls by name. Use the same form for types with `type` in place of `fn`. An unpinned rename changes the ID. Reusing the old name reuses its generated ID, so give an unrelated replacement a fresh explicit ID.

The builder prefixes the expanded source with the command name on its own line. Setup itself uses an empty command name. The encoder skips the program header and assigns one slot per top-level definition, including definitions with explicit IDs. The reader uses a slot only when the definition lacks an ID. This policy applies only to native tool builds. [Initializing an ordinary draft](../apps/author/readme.md) still assigns fresh IDs.
