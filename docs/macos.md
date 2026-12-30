# Native Apace on Apple silicon

The [native compiler](../compiler/macos/readme.md) builds itself and [apace-inspect](../apps/inspect/readme.md) on Apple silicon. It emits a relocatable Mach-O object for plain arm64 with a minimum deployment target of macOS 11.0. The Linux cross compiler and native compiler produce identical objects on the tested inputs.

The [Linux rebuild](../compiler/readme.md#rebuild-from-source), seed, plan format and expected ELF bytes are unchanged. The [instruction encoder](../compiler/macos/arm64.apace), [object writer and adapter](../compiler/macos/macho.apace), application and tests are written in Apace. Apple's linker turns the object into a locally signed executable that uses libSystem for process I/O.

## Target boundary in B

The Mac compiler shares scanning, graph checks and type layout with [b.apace](../compiler/b.apace). It extends staged writes, assigns loop destinations in `slots`, orders frames before lowering and specializes literal handling and byte accounting in `lower`. Linux B keeps its original storage decisions and instruction widths.

The [rebuild](../compiler/macos/readme.md#rebuild-from-linux-b2) selects the output target when assembling the compiler source. Both hosts use the same Mac target source, single canonical input stream and flag-free `run`.

| Shared decision | Target decision |
|---|---|
| Ordered internal operations 1–48, operands `aa` through `dd`, function starts, label-to-row map | Instruction sequences, widths, row-to-text offsets, branch fields |
| Entry row, value widths, input and output capacities | Frame order, loop storage, base register, representation of a borrowed address, prologues, adapter and faults |
| Source location at the current lowering event, diagnostic format | Cost of each row and fixed overhead, output format and fixups |

These tables are private and distinct from the [revision 0 plan](bootstrap-plan.md). Resolve the label operand in A for operations 3–4, B for 7–8 and C for 16. A call can go forward in B. The backend relies on B's traversal to construct calls to function entries and branches within functions. It accepts no external row stream.

`arm_width` calls the same `arm_row` encoder as emission, using zero for the unresolved branch PC and destination. Each block holds up to 24 instructions plus any separately counted literal words. Include a prologue on row zero and after each return. This keeps the label on the first prologue instruction. The size check uses the upper bound before register allocation and adapter compaction so a capacity failure retains its source location. Near the 16 MiB limit this can reject a program whose final compacted object would fit.

`emit_macho` walks the object one word at a time. It recomputes the small block for the current word and checks the recorded offsets, including the end of the final row. Keeping only scalar cursors alongside the output allows [staged writes](bootstrap-emitter.md#staged-writes) of four bytes per iteration. Replacing an array of cached instructions in that state would force B to copy the entire 16 MiB output at each step.

Keep B's 1,048,576-row ceiling, 256 MiB writable limit and 16 MiB output limit (the **whole object**, excluding the later linker product). Use [layout diagnostics](bootstrap-profile.md#limits-and-diagnostics) with detail 2 for output and 8 for storage.

## Optimizations

The [layout passes](../compiler/macos/layout.apace) and [optimizer](../compiler/macos/optimize.apace) run on both hosts when targeting Apple silicon.

- **Frame order.** After assigning slots, `relocate` takes the distance between consecutive function bases as each frame's size, using the high-water mark for the last frame. `frame_bases` sums the sizes of smaller frames and earlier ties. There are at most 1,024 definitions. Each slot keeps its offset within its frame, including one-past positions for empty values. Function IDs, code order and total frame size stay fixed. Calls and the adapter use the relocated slot table.
- **Loop storage.** A direct `(next s)` referring to the active state needs no temporary. If `finish` and every `stop` for that loop return the same binding, the result slot can hold the state throughout. Other exits keep separate storage so expressions can read the old state while constructing the result. The loop reserves two scratch slots for its bound and cursor after any private state and pending writes.
- **Nested writes.** Staging tag 7 accepts an array loop initialized from the exact state component being replaced. It must finish with that array and take one `next` of a single `put` per iteration. Neither the index nor the value may read the evolving inner array. The positive literal trip count must fit two words per iteration within the original array's word count. Dynamic ranges, dependencies and mismatched projections fall back to ordinary evaluation.
- **Commit order.** The compiler reserves the pending index and value pairs just before the inner bound and cursor. Row 50 records a checked byte or word update at the current cursor. Row 51 replays the pairs in order at the enclosing `next`, after evaluating the rest of the state. Repeated indices keep their last value. Reads of outer state see the original array and faults retain evaluation order. The inspector's 103-byte line needs 206 scratch words.
- **Array destinations.** For the first operand of an ordinary `put`, `place_update` lets a fill, nested update, call result or conditional write directly to the enclosing destination. The existing transfer rule drops a copy when the two locations coincide. Named arrays and projections keep their original lifetimes. Staged loop updates still check every pending write before committing.
- **Constant bytes.** Starting at a zero byte fill, `literal_run` walks outward through at least four consecutive updates with literal byte indices and values, a common destination and valid bounds. Row 49 carries the destination, total words, prefix words and outer expression. The traversal resumes at that expression's final phase. Each `literal_word` walks inward, taking the outermost write to each byte and leaving holes and padding zero. An `adr` addresses the read-only prefix in the same text atom. A branch skips the data. The row copies at most 64 words and clears the suffix. Dynamic and invalid indices retain their ordinary runtime checks.
- **Local registers.** `branch_targets` marks incoming jumps before layout. `allocate` forwards a preceding scalar result in `w9` to a matching first operand on fallthrough. For other short-lived values, `reserve` looks ahead at most 16 scalar rows. A value can stay in `w0`–`w7` if it is read and then overwritten before a control transfer, incoming label, call, possible array alias or conflicting register assignment. A slot's word index modulo eight selects its register. Flag 1 forwards `w9`. Flags 2, 4 and 8 mark register operands A, B and C. `allocated_row` tags only slot operands, leaving all 32 bits of literal values intact.
- **Layout.** The allocator re-encodes changed rows to compute the number of bytes removed. It records the adjusted offset of every row before resolving branch displacements. Emission checks the resulting widths. The extra tables increase the native compiler's own reserved frame space by about 18 MiB.

## ARM64 code and storage

Keep one zero-filled frame per function. Serial execution and the acyclic call graph exclude reentry. Preserve four-byte scalar slots, packed byte arrays with zero padding, full record strides, pairs and zeroed absent options. Evaluate all arguments before installing parameters. Retain caller storage through the callee's guarantee.

Use `x19` for the writable base. A borrowed array slot holds a **byte offset** in four bytes. Taking an address stores the offset, forwarding a borrow copies that offset, and dereferencing adds its zero-extended value to `x19`. Never truncate a process pointer. Load or store aligned slots through byte offset 16,380 directly and form addresses through offset 4,095 with immediate `add`. A single `movz` suffices for constants with either half zero. Other values use `movz` and `movk`. Use X registers for addresses and W registers for unsigned values.

Follow [Apple's ARM64 ABI](https://developer.apple.com/documentation/xcode/writing-arm64-code-for-apple-platforms). Keep SP 16-byte aligned, leave `x18` untouched and reserve `x16/x17` for linker stubs. Each function saves `x29/x30` as a 16-byte frame record, sets `x29` to SP and restores the pair before `ret`. Use `bl` for calls. Private functions preserve `x19–x28` and keep no scratch state across calls. Budget 16 bytes per active private call including `run`, plus the adapter's frame and host library stack. The adapter saves and restores every callee-saved register it changes.

| Operation | Lowering rule |
|---|---|
| Control | Emit little-endian four-byte instructions. Compute internal `b` and `bl` immediates as (target − branch PC) / 4. Check alignment and signed 26-bit range. For a conditional transfer invert the condition to skip one `b` (+8 bytes). This reaches across the full object even beyond the conditional branch range. |
| Scalars | Use `cmp` and `cset` with EQ, LS or HI. For checked addition use `adds` and fault on carry, for subtraction `subs` and fault on carry clear. Use `umull` and test the high half. Check byte results and narrowing against 255. |
| Division and bits | Reject zero before `udiv`, derive remainder with `msub`. Check the full shift count against 8 or 32 before variable shifts. Mask byte complements and left shifts to eight bits. Arithmetic failures go to 70. |
| Arrays and records | Compare the unsigned index against length before access, faulting on HS (71). Scale by the checked element stride. Use byte loads/stores for packed elements and word loops for disjoint copies. Skip zero extents, evaluate fill initializers once and clear padding. Preserve [staged writes](bootstrap-emitter.md#staged-writes), including all fields and source order for repeated indices. |

Use magnitude and direction to encode backward branches in checked unsigned Apace arithmetic. For a backward distance of `k` instructions encode `2^26 − k`. Count copy and fill loop bodies once in the size pass, independent of the runtime element count.

## Mach-O object and process entry

Reserve 884 bytes before sizing rows. The header and commands take 392 bytes. The 320-byte adapter template starts at file offset 392. `adapter_positions` removes padding and zero upper-half updates, then maps template indices to byte offsets for the entry call, branches and import relocations. Row layout uses 712 as its logical origin. The first fault entry lies 72 bytes before it, at logical offset 640. Both move earlier by the same amount when the adapter shrinks, preserving their relative displacements. The last 172 bytes hold zero or four alignment bytes, five relocations, five symbols and the padded string table.

Emit a little-endian `mach_header_64` with `CPU_TYPE_ARM64`, `CPU_SUBTYPE_ARM64_ALL` and `MH_OBJECT`. Use the SDK's `mach-o/loader.h`, `nlist.h`, `reloc.h` and `arm64/reloc.h` as field definitions. Write 64-bit sizes and addresses as low and high words. For this bounded object the high words are zero.

1. Write one unnamed `LC_SEGMENT_64` containing `__TEXT,__text` (regular instructions) and `__DATA,__bss` (`S_ZEROFILL`, writable extent W, no file bytes). Align both to four bytes. Put text at section address zero and BSS immediately after aligned text. Include `LC_BUILD_VERSION` for macOS 11.0 with fixed SDK field zero, `LC_SYMTAB` and `LC_DYSYMTAB`.
2. Emit text in fixed order, with `_main` first, shared fault exits, then functions in ID order. Keep text a single atom, without `MH_SUBSECTIONS_VIA_SYMBOLS`. Resolve private branches locally. Follow text with relocation entries in descending section offset, eight-byte aligned symbol table and NUL-prefixed string table. Zero all padding.
3. Define `_main` and private external `_apace_frames` in sections 1 and 2 with their section addresses. List undefined externals `_read`, `_write` and `__exit` (Darwin spelling of C `_exit`) afterward. Set the dynamic symbol ranges accordingly. Use external, four-byte relocations by symbol index with zero addends. For the frame base use `adrp` with PC-relative `ARM64_RELOC_PAGE21` and `add` with non-PC-relative `ARM64_RELOC_PAGEOFF12`. Use PC-relative `ARM64_RELOC_BRANCH26` for each imported `bl`.

The adapter implements the [bounded exchange and exit codes](bootstrap-target.md#exit-routines) through libSystem. Ignore argc and argv. Pass the descriptor in `w0`, buffer in `x1` and count in `x2`. Test the signed 64-bit return in `x0`. Keep the cursor, remaining length and descriptor in saved registers or stack slots across calls.

Read fd 0 directly into the entry input slot through EOF, allowing one extra byte in padding or the unused count slot even for capacity zero. Exit 64 immediately on that byte. Store the actual count and call `run` once. Reject an excessive result length with 66 before writing. Write only the indicated prefix to fd 1 for success or fd 2 for nonzero status. Advance on short transfers, skip empty writes and fail with 65 on negative results (including interruption) or a stalled nonempty write. Return normalized 0 or 1 from `_main`. Fault paths pass 64–71 to `__exit` and trap if it returns. Discard partial output on host failure or signal.

## First executable acceptance gate

Compile the unmodified [reversal fixture](fixtures/reverse.apace) twice in separate processes and compare complete objects. It exercises a private call, borrowed byte reads, checked updates, copies, branches and contracts. Also compile [reordered.apace](../compiler/fixtures/reordered.apace) to exercise a forward call. Require identical behavior across the two fixtures.

Transfer only successful objects to a fresh private directory on Apple silicon. For each object, use the following host commands with `work` set to that directory and the object named `reverse.o`. Stop on failure.

```sh
cd "$work"
otool -hv -l -rv reverse.o
nm -m reverse.o
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign reverse.o -o reverse
codesign --verify --strict --verbose=2 reverse
otool -hv -L reverse
```

Require arm64 object headers, the specified sections, symbols and relocations, then a thin arm64 PIE `MH_EXECUTE` linked to libSystem. The Apple linker supplies startup metadata, dyld bindings and the local ad hoc signature. Use fresh output paths. If signing separately, run `codesign --force --sign -` on the final executable before verification. Never sign the object or modify the executable after signing. Distribution signing and notarization are separate work.

Run each executable directly on Apple silicon with closed input after the listed bytes. Compare raw bytes, status and both streams. All stderr streams below must be empty.

| stdin (hex) | stdout (hex) | Exit |
|---|---|---|
| empty | empty | 0 |
| `00` | `00` | 0 |
| `61 62` | `62 61` | 0 |
| `00 ff` | `ff 00` | 0 |
| `61 62 63` | empty | 64 |

Also reject [cycle.apace](../compiler/fixtures/cycle.apace) at compile time with exit 1, empty stdout and exactly `02 19 02 00 00 00 00 00 00` on stderr. Keep test programs and any byte or object checkers in Apace. Host commands only orchestrate builds, process I/O and inspection.

## Native self-hosting checks

1. The encoder handles the 48 shared operations and Mac rows 49–51. Replay the [B fixture checks](../compiler/readme.md#rebuild-from-source) against Linux results, including exact diagnostics, arithmetic faults, late bounds failures and borrowed reads. The [target checks](../compiler/macos/readme.md#target-checks) exercise zero capacities, status routing, failed input, exits 66–71, a 64 KiB slot offset, branches spanning 2 MiB, frame ordering and nested loop updates.
2. Let S be the exact successor source. Linux B2 compiles S to a Linux executable targeting macOS. Feed S to that cross compiler to obtain M0.o. Link, verify and run M0 on the Mac. M0 compiles S to M1.o. Repeat with linked M1 to obtain M2.o.
3. Require byte equality of M0.o, M1.o and M2.o, then compare cross and native fixture objects, diagnostics and runtime results. Record source digests, capacities, target settings, SDK, linker and signing versions. Compare objects before linking so host metadata and signatures stay outside the compiler fixed point. Once verified, native edits need only the previous Mac compiler and Apple tools.

On this Mac all three objects matched. The native builds of the original planner and expander regenerated the Linux seed executables byte for byte. The native build of the original B source also reproduced Linux B2. This establishes a development self-build under the [existing seed assumptions](../bootstrap/seed/0/readme.md). Independent reconstruction and release qualification remain open.
