# Compiler C

C is the editable native compiler for Linux x86-64 and Apple silicon. It extends the [B language profile](../readme.md#whats-implemented) with [typed constants and array-length templates](#constants-and-array-lengths), [composite records, borrowed views and bulk array updates](#records-views-and-bulk-updates). It reads one canonical Apace program from stdin. Linux emits an executable and macOS emits an object to link. A rejected program produces the same [nine-byte diagnostic](../../docs/bootstrap-profile.md#limits-and-diagnostics) as B for the shared error cases.

## Build and use C2

[Build the tools](../../readme.md#build-the-tools) in a trusted checkout. The resulting `.build/c2` is ready to use on your host.

To rebuild C2 and run the full compiler checks, start with a [verified Linux B2](../readme.md#rebuild-from-source) or [Apple silicon mac2](../macos/readme.md). Follow the [seed precautions](../../bootstrap/seed/0/readme.md) and use a private executable temporary directory. From the repository root, set `b` to the path of that executable.

```sh
set -eu
umask 077
work=$(.build/c native "$b")
c="$work/c2"
"$c" < docs/fixtures/reverse.apace > "$work/reverse.image"
.build/storage "$work/reverse.image" 1024
```

On Linux, make the image executable and run it.

```sh
chmod 700 "$work/reverse.image"
printf ab | "$work/reverse.image"
```

On macOS, link with Apple's command line tools first.

```sh
mv "$work/reverse.image" "$work/reverse.o"
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$work/reverse.o" -o "$work/reverse"
printf ab | "$work/reverse"
```

Both print `ba`. The [storage check](storage.draft) prints writable bytes for C's fixed ELF or pre-link Mach-O layout. An optional budget in bytes makes the command fail if the image exceeds that amount. This measures the space assigned to Apace values and temporaries. It excludes native code, the host stack, allocator overhead and dynamic data. Resident memory depends on the pages actually touched.

## Constants and array lengths

Declare one template for functions that differ only in array capacity. A [named draft](../../apps/author/tests/sizes.draft) can use ordinary names for the instances.

```lisp
(const small u32 8192)
(const large u32 (mul (const small) 128))

(template read_byte size
  (contract
    (in (data (array u8 (const size))) (pos u32))
    (out u8)
    (require (gt (const size) pos))
    (ensure true))
  (body (at data pos)))

(fn read_header (export) (of read_byte (const small)))
(fn read_payload (export) (of read_byte (const large)))
```

Call `read_header` with an 8 KiB array and `read_payload` with a 1 MiB array. Both use the same contract. For a three-byte read, use `(and (le (u32 3) (const size)) (le pos (sub (const size) (u32 3))))`. This also handles capacities below three without subtracting past zero.

- A template has one `u32` parameter. Inside the contract and body, `(const size)` reads the supplied value, taking precedence over a global of the same name. Each template needs at least one instance.
- An instance has its own label, export and ID. Supply a literal, a constant reference or checked arithmetic. Use `(of read_block 8192 (use reader read_header))` in a named draft to bind a call in the template to a specific helper. Put shared bindings in the template body. The ordinary checker verifies every expanded function, including private helpers and unreachable branches.
- A named constant has type `u8`, `u32` or `bool`. Numeric initializers support `add`, `sub` and `mul`. All operands must have the declared type and every intermediate value must fit. Forward references are allowed. Cycles, duplicates and errors in unused constants fail the build. Use a `u32` constant for an `array` or `fill` length.

For direct C2 input, put the declarations immediately after `(apace 0)`. Use one canonical line per form, then definitions in ID order. The [executable example](tests/sizes.apace) includes explicit IDs and separate helper bindings for three capacities. The compiler expands the requested instances before ordinary name resolution, type checking and storage measurement. Only concrete functions and literals reach the backend. Each concrete body still contributes to code size.

C accepts up to 1,024 declarations and 1,024 ordinary definitions. The 1 MiB source limit applies before and after expansion. The [authoring tools](../../apps/author/readme.md#name-constants-and-packet-fields) use the same pass and lower packed byte layouts separately. Keep the draft to edit the templates after initialization.

### Diagnostics

Declaration failures use class 5 in the [nine-byte diagnostic](../../docs/bootstrap-profile.md#limits-and-diagnostics). The position is a zero-based input byte offset. The detail byte identifies the error.

| Detail | Meaning |
|---|---|
| 1 | Malformed declaration, expression or instance |
| 2 | Duplicate declaration |
| 3 | Too many declarations or definitions |
| 4 | Unknown constant |
| 5, 11 | Arithmetic outside the range of `u8` or `u32`, respectively |
| 6 | Wrong constant type |
| 7 | Circular constant dependency |
| 8 | Unknown template |
| 9 | Expanded source exceeds 1 MiB |
| 10 | Template without an instance |

Scanner errors retain their ordinary codes. Errors found by later passes, such as binding a helper with the wrong array length, refer to the expanded source. Use `apace-author canon` on the ID-bearing input to inspect that source.

## Records, views and bulk updates

Both stream and [process programs](../process/readme.md) support these forms on Apple silicon and Linux x86-64. The examples use [named drafts](../../apps/author/readme.md). Process programs can also [transfer data between arrays and vectors](collections/readme.md#move-data-between-arrays-and-vectors).

### Records

Fields can use the ordinary value types, including fixed arrays, pairs, other records and supported options. A record can refer to one declared later. Give every field once, in order, when calling `make`. Budgeted process programs can also [own vectors and frozen slices in a record](collections/readme.md#own-collections-in-a-record). Moving such a record transfers all its allocations together, including those in nested fields.

```lisp
(type packet
  (shape (record (kind u8) (payload (array u8 8192)) (bounds (pair u32 u32)))))

(fn first_byte (export)
  (contract (in (pkt $packet)) (out u8) (require true) (ensure true))
  (body (at (field pkt payload) 0)))
```

A field occupies its full size in words. Array elements use the whole record as their stride. Distinct record IDs remain distinct types. Cycles and layouts exceeding the image budget are errors, even for unused types. See [the record example](tests/records.apace) for a nested header, optional history and a table of packets.

### Borrowed views

Use one helper for subranges of arrays of different sizes. A view is a read-only reference with a start and a length. It takes three words regardless of the array capacity.

```lisp
(fn last_byte (export)
  (contract (in (data (view u8))) (out u8)
    (require (gt (len data) (u32 0))) (ensure true))
  (body (at data (sub (len data) (u32 1)))))
```

For example, `(call last_byte (view (field pkt payload) 8 4))` reads byte 11. Use `(view u32)` for words. A view starts from a named fixed array or a field or pair projection rooted in a binding. Bind a computed array with `let` before taking a view. To take a subrange, use another view as the source. The new offset is relative to that view and the entire range must fit inside it. A view can be bound locally, passed through helper calls, indexed with `at`, measured with `len` or copied into an array. It cannot be returned, stored in another value or modified. See [the view example](tests/views.apace).

### Copy and fill

| Expression | Result |
|---|---|
| `(copy dst offset (view src start count))` | Replace `count` elements starting at `offset` with the selected source elements. A bound view also works. |
| `(fill_at dst offset count value)` | Replace `count` elements starting at `offset` with the same value. |

Both return a fixed array of the same type as the named destination. Use matching `u8` or `u32` elements. All offsets and counts are in elements. A view index is relative to the view. An empty range may start at the end. An invalid range or index stops the program with status 71.

The [overlap example](tests/ranges.apace) copies from the original array even where the source and destination overlap. A native loop handles the range after a single set of bounds checks. Direct loop updates such as `(next (fill_at dst i 1 0))` can reuse the destination. A direct copy from an independent input can do the same. [The loop example](tests/updates.apace) patches a 1 MiB array 131,072 times without copying the whole array on each iteration.

## Edit the compiler

Use [apace-author](../../apps/author/readme.md) to read the whole program for your target. The shared [driver](driver.apace) calls the same passes on both hosts.

```sh
target=linux                 # use macos on Apple silicon
.build/c assemble "$target" --draft > "$work/edit.apace"
apps/author/apace-author focus "$work/edit.apace" infer_types
```

After reviewing a change, put the edited definitions back in their source files. Use `format` and keep the first line of each definition in column one. Rebuild with your current C2.

```sh
next=$(.build/c develop "$c")
```

`develop` builds the current files without updating or requiring a new manifest. It requires C1 and C2 to agree and runs behavior tests. Use only trusted edits. The pinned build also checks C0, input digests, the assembled stream and fixture bytes. Use C2 to compile the assembled draft.

| Source | Responsibility |
|---|---|
| [specialize](specialize.apace) | Check typed constants, plan the source ranges for each instance and emit a concrete stream. |
| [scan](scan.apace), [grammar](grammar.apace) | Read tokens, retain byte locations and assign grammar roles. |
| [names](names.apace) | Resolve forward references and reject cycles, including unused edges. |
| [types](types.apace), [records](records.apace), [storage](storage.apace) | Schedule signatures before bodies, infer types and check sizes before multiplying. |
| [operations](operations.apace), [Mac view handling](macos/views.apace) | Lower borrowed reads and range updates. Keep dynamic view lengths and indices intact during ARM64 optimization. |
| [driver](driver.apace), [rows](rows.apace) | Check the entry signature, pass the typed tables to `emit_program` and report errors. Both backends use the same transfer row. |
| [Linux lowering](linux/lower.apace), [ELF](linux/elf.apace) | Stage updates, assign slots, lower to rows and emit x86-64 code. |
| [Mac lowering](macos/lower.apace), [frames](macos/frames.apace) | Place frames and lower to ARM64 rows. Reuse the [Mac backend](../macos/readme.md) with C's page tables and output bound. |

When changing a pass, check its helpers on the full range of inputs their contracts admit. For example, a node index can fit the table while the fields following it extend past the end. [Name resolution](names.apace) checks those spans before reading them. [Mac lowering](macos/lower.apace) checks that a slot and its displacement fit before converting a word offset to bytes. An invalid row uses the existing compiler diagnostic path. Keep the [process compiler edits](../process/frames.txt) in sync with any changes to the pass results.

[`same_word`](specialize.apace) compares two tokens by length and source bytes. Both token indices must be in range. Two empty tokens compare equal without reading source bytes. Equal nonzero lengths require both spans to fit in the source buffer. A malformed span returns false. See the [boundary tests](../../verification/scalar/tests/guards.apace).

To follow specialization, start with `specialize`. Ordinary streams pass through without an extra scan. For an extended stream, `collect_bindings` indexes the declaration prefix, and `resolve_constants` evaluates pending constants until they are resolved or a pass makes no progress. `plan_instances` selects four ranges per instance — the function header, template contract and body opening, per-instance bindings, and template body. `render_instances` copies those ranges into a single bounded output, replacing constant references at token boundaries. Keep its byte loop eligible for staged writes when changing its state. Copying the 1 MiB output on every iteration makes large programs prohibitively slow.

On Apple silicon, [the builder](../sources.draft) includes the shared Mac backend alongside C’s [frame and output handling](macos/frames.apace) and [read and literal handling](macos/views.apace). The [B versions](../macos/b.apace) belong only to the Mac B build. Each ID must occur once. When changing the shared file list, update the [startup adapter](../../bootstrap/start.c) too.

The target supplies one implementation of `emit_program`. Both have the same ID and contract. Fixed-array arguments borrow the tables read-only. Returning large values from separate passes still costs space, especially on Linux.

## Storage and dynamic allocation

C allows up to 448 MiB of writable storage per stream image. The Linux compiler uses 374,826,212 bytes, the Linux-hosted Mac cross compiler 454,381,460 and the native Mac compiler 226,033,984. The limit leaves ordinary byte offsets below bit 29, which the Mac backend uses to identify local base registers. The page tables include the one-past-end page. The source and image limits remain 1 MiB and 16 MiB.

For applications that allocate as input arrives, build the [process tools](../process/readme.md#dynamic-collections) with C2. The [collection front end and native checker](collections/readme.md) support typed vectors, borrowing, frozen slices, owned records and a build-time byte budget on both hosts. The budget includes old storage during growth. The [packet example](collections/packet.draft) combines a record, views, bulk updates and two independently owned vectors. The [catalog example](collections/catalog.draft) owns a table of ordinary records inside another record. The [alphabet example](collections/alphabet.draft) builds a vector whose rows own collections and reads them through [scoped row borrows](collections/readme.md#store-rows-that-own-collections). The stream target uses only fixed storage. [Dynamic ownership](../../docs/dynamic-ownership.md) describes the broader design.

## Reproduce the build

The [builder](build.draft) checks [the inputs](sha256sums) and compares native images before linking. On Linux, B2 cannot assign enough storage for C. A [capacity-only change](bridge.draft) to a temporary copy of B provides a compiler that can. The builder checks this source and image and requires the compiler to reproduce itself. It retains both next to C0. The Mac compiler already fits C's native frames within its original limit.

To reproduce the Mac build from Linux, run these commands on Linux and transfer the resulting directory to the Mac.

```sh
cross=$(.build/c cross "$b")
printf '%s\n' "$cross"
```

On Apple silicon, set `cross` to the transferred directory.

```sh
work=$(.build/c bootstrap "$cross")
.build/macos-tests "$work/c2"
```

Only the checked C0 object is linked from the transfer. The cross build checks it and the 16 reference objects against the earlier Mac cross compiler. Native builds compare all three generations, [diagnostics](../tests/diagnostics.draft), [front-end and storage boundaries](tests/run.draft) and [backend conformance](../conformance/readme.md). For the process target, run `.build/test "$work/c2" process`. These are development checks. They provide no independent proof of compiler correctness.
