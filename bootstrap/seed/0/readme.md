# Apace 0 development seed

The [Linux x86-64 rebuild](rebuild.md) recovers the planner and expander, rebuilds both twice and runs two example programs. It needs no existing Apace installation, Python or external assembler. Use the resulting pair for isolated compiler development. Release qualification and [independent reconstruction](../../../docs/bootstrap.md#rebuilding-from-the-seed) remain separate.

## What the first build trusts

There are two executable inputs. [expander.elf](expander.elf) is the complete 92,768-byte Apace expander, stored without execute permission. [planner.plan](planner.plan) contains the 8,007 operations it expands into the first planner. A change to either can change which checks the compiler performs. Keep arbitrary plans away from this expander.

| Tool | Frozen source | Plan bytes | ELF bytes |
|---|---|---:|---:|
| Planner | [planner.apace](../../planner.apace) | 146,413 | 125,310 |
| Expander | [expander.apace](../../expander.apace) | 120,776 | 92,768 |

The planner executable and expander plan are derived. [products.sha256](products.sha256) pins their expected bytes. [sha256sums](sha256sums) pins the two inputs, these expected digests, the sources, examples, review maps and instructions. Its paths are relative to the repository root. Retain a trusted copy of the manifest digest outside this directory. Someone who can replace the files and the manifest together can make local checksum verification pass.

The Linux kernel, processor or emulator, file utilities and source of the expected digests also matter. A repeated build detects differences. A compiler that always reproduces an incorrect translation could pass. The review aids below carry no authority to publish or execute other programs.

## Origin

A temporary Python implementation of the [emission rules](../../../docs/bootstrap-emitter.md) generated candidate plans for both sources. A separate Python encoder supplied an initial expander image. Under Unicorn with modeled Linux system calls, the Apace expander expanded the candidate planner plan. That planner translated both Apace sources. The Apace expander expanded the resulting plans. The saved plan and image are Apace outputs that matched the temporary implementations byte for byte.

This preserves that ancestry. The Python implementations and emulator harness are outside the rebuild. The saved executable is the ordinary output of the Apace expander source. The proposed hand encoding and independently reviewed first plan are deferred.

## Following a row

[planner.map](planner.map) and [expander.map](expander.map) are generated review aids from the temporary traversal. For the expander, use the regenerated `expander.plan` alongside its map. Offsets and rows begin at zero. Ends are exclusive. Frame addresses are byte offsets from the writable base.

| Record | Fields after the record name |
|---|---|
| `fn` | ID, label, first requirement row, first body row, first guarantee row, end row, frame base, result, scratch start, frame end |
| `bind` | Name, source byte at declaration, slot, byte width. Aliases can share slots. |
| `stage` | State name, first evaluation row, first commit row, end row, number of element writes |
| `write` | Bounds-check row and corresponding element-write row |
| Three numbers | Starting plan row, starting ELF file offset, source byte of the responsible expression or enclosing form. Continue up to the next numeric entry or adapter. |
| `adapter` | Total rows and starting file offset of the fixed stream adapter |

Plan row `r` is on line `r + 2`. For example, in the planner, `write 7751 7816` links an index check to a byte store. Both map to the `put` at source byte 65,647. The check begins at file offset 121,390 and the store at 122,544. The enclosing writer update begins at row 7,748. All eleven index checks precede its first commit at row 7,816.

To review a change, follow the binding and branch operands in the plan, derive the [template bytes](../../../docs/bootstrap-emitter.md#instruction-templates) and compare the indicated image range. The [fixed prefix and adapter](../../../docs/bootstrap-target.md) need separate inspection. The maps cover emitted rows. They cannot show that no operation was omitted.

## What was checked

- Starting from isolated copies, the documented commands reproduced both plans and images in an x86-64 Linux guest under QEMU and in an amd64 container under OrbStack on Apple silicon. The guest ran a Linux kernel with BusyBox and no Python. Both exercised actual Linux loading and system calls. Physical x86-64 hardware remains untested.
- Both builds reproduced the saved reversal and staged-write images and ran the examples. A missing definition produced the expected nine-byte diagnostic. A late out-of-range branch produced no executable prefix. A changed planner plan with the original manifest failed before execution.
- Additional guest tests exercised split input, malformed plan rows, oversized source and failed output to `/dev/full`.
- A separate mechanical pass checked the recorded frame boundaries, row widths, explicit transfer destinations and mapped check/write pairs. It walked predecessors from each write and checked for a path from function entry bypassing the matching check or an intervening write to the index slot. This covered 256 planner writes and 597 expander writes under the specified calling convention. This is a consistency check of these plans. Independent source correspondence review remains open.

## Keeping this build reproducible

Preserve this directory together with every path in the manifest. Keep revision 0 sources and examples stable while developing the [next compiler](../../../docs/bootstrap-stages.md#the-first-compiler-revision). For a replacement, preserve the previous inputs, identify the exact producing tools, compare both generations and review every changed instruction or plan range before adopting a new digest. A failed comparison leaves the previous seed in place.
