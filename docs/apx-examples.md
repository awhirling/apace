# APX · The reversal image

Design fixture for [APX 0](apx.md). Decode each pair of hex digits in [reverse.apx.hex](fixtures/reverse.apx.hex) as one byte, ignoring whitespace. The resulting `reverse.apx` is 1,345 bytes. It uses the same [source](fixtures/reverse.apace) and [73 rows](fixtures/reverse.plan) as the [bootstrap reversal](bootstrap-cases.md#reversal-image).

**Try changing just byte 36 from `02` to `03`.** The image now advertises room for three input bytes. Its input array still occupies four bytes after padding, so the layout checks pass. The release check must reject the mismatch with the two-byte source signature. A check covering only the instructions would miss it.

To see the consequence, give the changed image `abc` in an isolated model. The host now lets three bytes reach `run`. Its unchanged `used ≤ 2` check stops the call at the first trap site.

Follow the [APX compiler walkthrough](../compiler/apx/readme.md) to rebuild this image from source, list its declarations and compare it byte for byte with the fixture. [Compare the changed image](../compiler/apx/readme.md#catch-a-change-the-inspector-accepts) with a reconstruction from the Linux expansion to see the mismatch at byte 36.

## Deriving the bytes

The [plan header](bootstrap-plan.md#bytes-on-disk) is `plan 0 2 2 60 24 27`. It gives `N = M = 2`, `W = 60`, `B = 24` and entry row 27. Take the ID of the definition exporting `run` from the source. The deepest path is host → `run` → `exchange`, with two return addresses.

| File interval | Text interval | Contents |
|---|---|---|
| `[0, 64)` | — | Header |
| `[64, 74)` | `[0, 10)` | Faults 67, 68, 69, 70 and 71 |
| `[74, 549)` | `[10, 485)` | `exchange`, rows 0–26 |
| `[549, 1345)` | `[485, 1281)` | `run`, rows 27–72 |

Start the [row expansion](bootstrap-plan.md#row-dictionary) at text offset 10. Row 27 starts at `E = 485`. The end of the final return gives `C = 1281`. The complete header should read as follows.

```text
41 50 58 00 00 00 00 00 01 00 00 00 01 00 00 00
01 05 00 00 e5 01 00 00 3c 00 00 00 10 00 00 00
18 00 00 00 02 00 00 00 02 00 00 00 00 00 00 00
be 55 31 7a 27 74 4f 08 a5 22 b0 8f 10 bb 2f 76
```

Cross-check against [reverse.hex](fixtures/reverse.hex). Compare ELF file bytes `[321, 1592)` with APX file bytes `[74, 1345)`. All 220 function instructions retain their sizes. Only the displacements of 20 fault branches change. For each, replace the old destination `241 + 10 × (status − 64)` in ELF file coordinates with `2 × (status − 67)` in APX text coordinates. Compute the displacement from the end of the instruction in the same coordinates as its destination.

For example, the guard in row 1 ends at text offset 34 and targets offset 2. Its displacement is −32, encoded as `e0 ff ff ff`. The call in row 35 ends at 612 and targets 10. It keeps the original `e8 a6 fd ff ff`. No ELF headers, Linux exit routines or stream adapter appear in the image.

## One invocation

Start with 60 zero bytes. Put `61 62` at workspace offset 24 and the word 2 at offset 28. The host places its return address on the stack. Enter at text offset 485. The private call occupies the remaining eight stack bytes. On return check the following workspace fields.

| Offset | Expected bytes | Meaning |
|---|---|---|
| 24 | `61 62 00 00` | Preserved input and padding |
| 28 | `02 00 00 00` | Input length |
| 32 | `00 00 00 00` | Success |
| 36 | `62 61 00 00` | Result and padding |
| 40 | `02 00 00 00` | Result length |

The host exposes exactly `62 61`. Check every input of length zero, one and two against a direct reversal of the input prefix. The original image must refuse a third byte at the host boundary.

## Cases for a reader and checker

Start each case with the original file. Count numbered bytes from the start of the file and entry offsets from the start of text. Exercise changed code only in an isolated model.

| Change | Expected finding |
|---|---|
| Truncate at any byte or append a zero | Reject the incomplete header or length mismatch. |
| Set format, machine or interface to an unknown value, or set a flag | Report unsupported. |
| Set `E` to 8 or 1,281 | Reject entry in the fault sites or at end of text. |
| Set `B` to 25, `W` to 40 or `M` to 4,294,967,295 | Reject misalignment or insufficient room without wrapping. |
| Set `E` to 486 | Parses. The entry lands inside the first instruction of `run`. |
| Set `W` to 44 or `K` to 8 | Parses. The visible frame fits, but scratch extends to 60 and the private call needs the second return slot. |
| Set byte 36 to `03` and supply `abc` | Parses. Entry requirement fails with code 67 at text offset 0. |
| Set byte 104 to `02` and supply `ab` | Row 2 selects destination index 2. Bounds fault 71 at text offset 8. |
| Set byte 689 to `00` and supply `ab` | Row 37 jumps to row 38, which overwrites the reversed result. Guarantee fault 69 at text offset 4. |

## What has been checked

During design, a temporary expansion of the plan matched the saved ELF function bytes under the old layout. Under the new layout it matched the complete APX function range reconstructed by redirecting the fault branches in the saved code. The [inspector tests](../apps/inspect/tests/readme.md#apx-checks) check every proper prefix, a trailing byte and the invalid header cases above.

An x86-64 emulator ran all 65,793 input prefixes at each of two placements. Text began at `0x400000` and `0x200000000` respectively, with workspaces at `0x10000fc4` and `0xffffffc4`. Both runs checked the input, status, result, lengths, padding and return stack. The three trap cases reached the expected sites at both placements.

These checks cover this fixture under a model host. Native host enforcement and independent release qualification remain open.
