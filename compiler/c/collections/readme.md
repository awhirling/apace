# Dynamic collections

The [process compiler](../../process/readme.md) accepts growable vectors and immutable slices on Apple silicon and Linux x86-64. The application sets a logical length limit. The person building it sets a byte budget. The compiler checks ownership and a conservative bound on the storage before it emits an object.

## Try it

Set `c` to a [native C2](../readme.md#build-and-use-c2) executable. Start at the repository root.

```sh
set -eu
work=$(mktemp -d)
.build/build-process "$c" "$work/tools"
p="$work/tools/apace-process"
"$p" --init compiler/c/collections/reverse.draft > "$work/reverse.apace"
"$p" --heap-bytes 15872 --check "$work/reverse.apace"
"$p" --heap-bytes 15872 "$work/reverse.apace" "$work/reverse"
"$work/reverse" hello
```

[The example](reverse.draft) prints `olleh`. It takes the length from its argument, builds the answer in a vector, then passes an immutable slice to the writer. Try a budget of 15,871 bytes. The compiler rejects that build even if you intend to run it only on short inputs.

Use `apace-author` to format, inspect and edit the initialized program. Use `apace-process --heap-bytes N` for both checking and building. The standalone stream compiler and verification tools still use the fixed-storage profile.

## Write a vector

```lisp
(let v (vector u8 (min requested (u32 512)))
  (unpack (after ok) (push v 65)
    (let answer (if ok (load after 0) 0)
      (discard after answer))))
```

A vector has one owner. Moving it, even into a call or an unsuccessful append, ends the old binding. In this example only `after` can be used after the push. Read any data needed from `v` before moving it. The owner must be returned, frozen or discarded on every path.

| Expression | Effect |
|---|---|
| `(vector T n)` | Start empty. Choose `u8`, `u32`, `bool` or a record and an unsigned limit. Zero is valid. |
| `(edit xs n)` | Copy a fixed array, view, slice or loan into a fresh vector. Its length must fit. For a computed array whose type cannot be inferred, supply the exact array type with `as`. |
| `(len v)`, `(limit v)` | Read the initialized length or the logical limit without moving the owner. |
| `(load v i)`, `(store v i x)` | Read or replace an initialized element. A store returns the successor. |
| `(push v x)`, `(extend v xs)` | Append an element or a whole fixed array, view, slice or loan. Use `unpack` to bind the successor and a boolean. A refusal preserves the old contents. |
| `(truncate v k)` | Return the same owner with its first `k` elements. This cannot increase length. |
| `(borrow (r v start count) body)` | Run the body with a read-only view of an initialized subrange. The owner stays read-only until the body ends. |
| `(borrow (row rows i) body)` | Read one [row with owned fields](#store-rows-that-own-collections) without allocating a copy. |
| `(freeze v)` | Consume the owner and transfer its storage to an immutable slice. Bind it with `let`, move it into a record or return it from a private helper. |
| `(len xs)`, `(at xs i)` | Read a slice or loan. Use `edit` to obtain an independent writer. |
| `(discard v result)` | Release the backing storage before evaluating the result. |

Out-of-range reads, stores, loans, edits and truncations fail a precondition. Append returns false only for a logical limit refusal. If the host cannot provide admitted storage, the program faults. It cannot silently treat a host failure as a full vector.

## Move data between arrays and vectors

A [native view](../readme.md#borrowed-views) borrows part of a fixed array. A loan borrows part of a vector. A frozen slice owns the allocation transferred by `freeze`. Both kinds of borrow are read-only and must stay within their source’s lifetime.

| Operation | What happens |
|---|---|
| `(edit (view data start count) limit)` | Copy the selected elements to a new owner. The source stays usable. |
| `(extend v part)` | Append a native view, array, loan or frozen slice. The element type must match. Bind the successor and success flag with `unpack`. |
| `(copy dst offset part)` | Return an updated fixed array, reading from a native view, loan or frozen slice. Borrow or freeze an owned vector first. |

Fixed-array transfers accept matching bytes, words or ordinary records. Native array views support bytes and words. The destination range must fit even for an empty transfer. An invalid range exits with status 71 for a native view or 68 for a record copy. Copying a loan or frozen slice into a fixed array needs no extra vector allocation. Views and loans cannot be stored in a record.

The [packet example](packet.draft) borrows two subranges of the same record field, appends through a helper that also owns a word vector, then copies the resulting offsets and text into arrays. Its [build instructions](../../process/readme.md#dynamic-collections) use a 1,024-byte heap budget.

## Own collections in a record

A vector, frozen slice or another owned record in a field makes the whole record an owner. It can also have ordinary fields, including fixed arrays and ordinary records. Use `make` to move each allocation into its field. No payload is copied.

```lisp
(type batch
  (shape (record (tag u8) (data (vector u8)) (offsets (vector u32)))))

(fn clear (export)
  (contract
    (in (row $batch)) (out (same row))
    (require true)
    (ensure (eq (len (field result data)) (u32 0))))
  (body
    (unpack (tag data offsets) row
      (make $batch (tag tag)
        (data (truncate data 0))
        (offsets (truncate offsets 0))))))
```

- **Read.** Use `(field row tag)` for an ordinary field. Use collection operations such as `(load (field row data) i)` or `(len (field row offsets))` on an owned field of a named record. A loan of one field prevents moving or discarding the record until the loan ends.
- **Update.** Use `unpack` to consume the record and name all fields in declaration order. Each collection now has its own binding. Moving just one field out with `field` is an error. Rebuild the record with `make` to carry the updates together.
- **Pass or return.** A private helper can accept a record alongside other independent owners. Returning `(same row)` preserves the identity of each owned field in order, even when two fields have the same type. Contracts can read ordinary fields, collection lengths and vector limits. A private helper with no owned inputs can return a new record with `(out $batch)` if every owned field is fresh.
- **Release.** Use `(discard row result)` to release every owned field before evaluating `result`. After unpacking, release or transfer each vector separately. A frozen slice releases its storage at the end of its binding unless moved. A slice field owns frozen storage. A slice parameter only borrows it.

The [line example](records.draft) builds a record with two vectors and a frozen slice, passes it through a loop and copies the result to the output block. Its [build instructions](../../process/readme.md#dynamic-collections) use 1,536 bytes. Each field counts separately toward the storage and owner limits. Moving or repacking the record adds no allocation.

## Nest records and build a vector of rows

The [catalog](catalog.draft) keeps an input slice next to a table. Its table owns a vector of entries.

```lisp
(type catalog
  (shape (record (items $table) (source (slice u8)))))
(type table
  (shape (record (rows (vector $entry)) (active bool))))
(type entry
  (shape (record (offset u32) (name u8) (visible bool))))
```

Moving a catalog moves the rows and the input together. A helper returning `(same book)` must preserve every allocation in its original field, including those inside the table. A loan from the rows keeps the whole catalog live. Use `(unpack (items source) book ...)` and then `(unpack (rows active) items ...)` to move the two owners independently. Discarding the catalog releases both.

A vector stores each ordinary row by value. For example, `(load (field (field book items) rows) i)` returns an independent entry. Use `store` to replace a whole row. A push that exceeds the limit returns the unchanged vector and `false`. An entry can include other ordinary records, fixed arrays, pairs and supported options. It cannot contain an owner or a loan anywhere in its fields. Two record types with the same fields still have distinct identities.

Limits, lengths, indices and borrow ranges count **rows**. A frozen `(slice $entry)` or a loan from the vector supports `at`, `edit`, `extend` and `copy`. A matching fixed array works as the source of `edit` or `extend` and as the destination of `copy`. See the [process build instructions](../../process/readme.md#dynamic-collections).

For both ordinary and owned rows, `push` does work proportional to the incoming row. `extend` does work proportional to the rows it adds. Neither operation copies existing rows or moves their index, even at a block boundary. The first nonempty write reserves address space for the checked table bound. Large tables use physical memory as their pages are touched. The process still needs enough address space for the reservation.

## Store rows that own collections

A vector can own records that contain vectors, frozen slices or nested owned records. The [alphabet example](alphabet.draft) builds 26 rows of this type and reads them through a private helper.

```lisp
(type entry
  (shape (record (name (slice u8)) (positions (vector u32)))))
```

Use `(vector $entry 26)` to start an empty table. Construct each entry with `make`. Both `push` and `store` **consume the incoming row**, including all of its collections. On a full vector, `push` returns the unchanged vector and `false` and releases the incoming row. Check `(gt (limit rows) (len rows))` before pushing if you need to retain it on refusal.

Rows share one allocation. Each child keeps its length and limit. When the compiler can see that the program only appends rows, it packs their initialized elements together. In the [messages example](messages.draft) all 100 messages have a limit of 1,024 bytes. Only the last one fills it. The other 99 messages each use one word for their one byte of text.

Replacing a row with `store` takes time proportional to the incoming row, including any nested contents. It never needs to move neighboring rows or grow the table allocation. This holds even when [every row grows to its limit](tests/scatter.draft) or the program [repeatedly resizes one row](tests/resize.draft). Looking up a row takes constant time, plus the cost of any data you copy.

The compiler sets aside room for replacements within the checked heap bound. [Copying or nesting a table](tests/spill.draft) skips unused space and superseded rows.

Choose how to read a row based on how long you need it.

- **Borrow** with `(borrow (item rows i) body)` to inspect a row of a vector, slice or loan. For example, `(borrow (item rows i) (at (field item name) 1))` reads one byte. The row and its collections cannot escape. The source stays live and read-only throughout the body. The borrow allocates no new collection storage.
- **Load an independent row** with `(load rows i)` on a vector or `(at rows i)` on a slice or loan. Bind it with `let` or `unpack`. Each child has a fresh owner with the stored length, limit and contents. The new row can outlive the table. Transfer or discard it on every path.

To change one field, load a row, unpack it and store a replacement. This expression returns the successor table. It requires a valid row and a nonempty positions vector.

```lisp
(unpack (name positions) (load rows i)
  (store rows i
    (make $entry (name name) (positions (store positions 0 offset)))))
```

`freeze` keeps all rows together. `edit` and `extend` copy a matching slice or loan into independent storage. Truncating the table makes removed rows inaccessible. An append can reuse their original space. Discarding the table releases the whole allocation. Fixed arrays cannot contain owned rows, and record definitions must be acyclic.

## Functions and control flow

A private helper with one owned parameter must return that owner as `(same name)` or `(pair (same name) bool)`. Returning a newly created owner of the same type is an error. Contracts can compare lengths and limits on entry and return, and inspect the returned boolean. See [append](tests/grow.draft).

A helper can take several independently owned vectors or records. Return one successor per owner, in parameter order. A pair of owners uses `(out (pair (same a) (same b)))`. For three or more, nest pairs on the right. Use `unpack` to name all successors together.

```lisp
(fn clear_first (export)
  (contract
    (in (a (vector u8)) (b (vector u8)))
    (out (pair (same a) (same b)))
    (require (and (gt (len a) (u32 0)) (gt (len b) (u32 0))))
    (ensure true))
  (body (pair (store a 0 0) (store b 0 0))))
```

In `(unpack (x y) (call clear_first left right) body)`, `body` owns `x` and `y`. It cannot use the old bindings. An owner cannot be passed twice or moved during a loan. A helper cannot swap even two same-typed owners. Passing an owner keeps its allocation in the caller’s live set and adds no second charge. The [three-vector example](tests/owners.draft) includes a scalar argument, forwarding and postconditions on individual results.

Use `(slice T)` parameters for nonescaping reads of a frozen binding or loan. A helper without owned parameters can return a freshly frozen slice. A loan cannot escape, even through a helper. See [the slice tests](tests/slices.draft).

Both arms of a conditional must leave the same live owners in the same positions. A loop can carry one vector or one owned record. Each `next` returns its successor. An early `stop` and the normal `finish` must agree on the returned owner and surrounding lifetimes. The checker considers an empty loop too.

Keep owners out of options, fixed arrays and the exported signature. To store a collection in another vector, give it a named record field. The full [dynamic ownership design](../../../docs/dynamic-ownership.md) also describes shared slices and richer contracts that this target does not yet implement.

## What the budget counts

The bound covers **live vector and slice payload allocations**, including unused capacity and replacement storage. Fixed arrays, compiled frames, host stack, allocator metadata, code and other process memory are outside this number. The process target checks its [frame limit](../../process/readme.md) separately.

- A block holds 512 bytes. A scalar vector uses one byte per byte or boolean and four per word. Empty vectors allocate lazily. The static check allows for the full declared limit rounded up to blocks.
- In record vectors each scalar field occupies one four-byte word. Add field widths for records and pairs, multiply by the length for arrays and include a presence word for options. Each record occupies at least one word. All rows share one allocation. The maximum row count times its width in words must fit in `u32`. Use a guard or `min` to bound a dynamic limit.
- A row with owned fields needs one word for an index entry or a length. Each collection in the row uses two words for its limit and length, followed by its initialized payload rounded up to whole words. Bytes and booleans pack four per word. A nested table with owned rows needs one more word for its packed size and includes its own index.
- The compiler takes the smaller of two bounds for a local table. One allows every row to hold the largest proven payload for each field. The other sums possible writes, including calls and loop iterations. Each replacement counts as another write. Branches, refusals, unknown loop counts and repeated replacements can make this estimate conservative. A frozen result keeps its bound across calls. A mutable table returned inside a new record must allow for future writes by the caller.
- In the messages example the 99 short rows need five words each, including the index, sequence number, length and limit. The last row needs 260 words. The table fits in six blocks. The helper's byte vector can use two blocks and retain one old block during growth. The total is nine blocks, or 4,608 bytes.
- In the alphabet example each field needs three words. All 26 rows and their index fit in two blocks. The incoming row owns two more blocks. The bound is four blocks, or 2,048 bytes. A table uses one of the 16 allocation slots. Constructing or loading an independent row also needs slots for its live children.
- A catalog entry uses three words. A limit of 42 entries needs 504 bytes rounded up to one block. A limit of 43 needs two blocks, or 1,024 bytes.
- Record vectors reserve their backing storage once. Scalar vectors normally double capacity or fit a larger append, up to the rounded limit. The old allocation remains live until copying finishes. With a maximum of `B` blocks, the old allocation can occupy at most `B − 1` blocks during growth. A zero limit costs zero.
- For each live set, sum the rounded maxima and add the largest possible old allocation among scalar vectors. A 513-byte vector therefore costs up to three blocks. The reverse example has a limit of at most 16 blocks, so the compiler allows for 16 + 15 blocks. Storage released before the next allocation can be reused. Branches contribute their maximum. At a call, the checker adds the callee's peak for its own allocations while retaining the caller's live set.
- The checker uses literals, fixed array lengths, known sequence bounds, simple bindings and either side of `min`. A checked precondition or branch guard can tighten a scalar limit, a native view length or a read-only slice length. A view is also bounded by its source capacity and its requested count. In the reverse example, `(require (le (len data) (const block_size)))` proves that the input view, and therefore the new vector, has at most 8,192 elements. The checker leaves the requested length unchanged.
- Comparisons using `le`, `gt` and `eq` contribute only where the comparison is guaranteed. This includes both sides of a true conjunction and the right operand of a short-circuit expression under its guard. Bounds expire on leaving the branch. An unproved limit still uses the full `u32` range.
- The current check tracks up to 16 simultaneous owners per function, including empty ones, and 16 backed slots across calls. It reserves the `cv_` namespace and the runtime IDs. Raw scratch operations and manual buffer handles are unavailable in this mode.

## Compiler implementation

[The process build](../../../apps/build.draft) assembles `lower-forms` from [the table definitions](front.draft), the drafts in [front](front/) in filename order and the [command helpers](../../../apps/cli.draft). List new front end files in [apps/programs](../../../apps/programs). The [driver](driver.draft) passes the canonical source to this native Apace program.

[The front end](front/passes.draft) processes callees before callers and checks every definition, including unused ones. The [expression walker](front/expressions.draft) emits ownership events in evaluation order. Each constructor and binding has a distinct identity. The [record code](front/records.draft) tracks the ordered allocation identities of nested records. The [row helpers](front/rows.draft) generate readers and writers and track how many words each table can need.

Each pass uses stable source positions to identify fields and tables. If a bound changes, the driver saves the new bounds and runs another pass. This handles rows loaded from one table and stored in another. Once the bounds settle, the [native checker](check.apace) verifies ownership transitions and computes the storage bound. Only then does the driver pass the [sorted definitions](front/output.draft), including the [private runtime](runtime.apace), to the process compiler. The application runs on its own.

Ordinary rows use a fixed stride. For rows with owned fields, the [front end](front/passes.draft) chooses a layout at each table constructor. It [counts](front/limits.draft) all writes and tracks the subset due to `store` through the same calls and loop bounds. Each write includes one word in addition to the payload.

- **Packed rows** use a reverse index of end offsets at the back of the allocation. Append-only tables start the data at word zero. If the sum of writes is the tighter bound, the runtime reserves a prefix for all replacements on the first append. The original rows grow forward from the end of the prefix. The sum of the prefix, original rows and index fits the write bound even if every replacement uses fresh space.
- **Fixed positions** apply when a table can be edited and its maximum row count times its maximum row width is less than or [equal to the write bound](tests/distributed.draft). Each position starts with the actual length followed by room for the largest payload. A replacement overwrites just that length and the live data. Mutable tables returned inside a new record and independently loaded nested tables also use fixed positions.

In a packed table, the first replacement starts one word into the prefix. Each replacement saves the original row's end in the word before its new payload and its length in the last word of the original row. The index now points directly to the new payload. An original end is always greater than the prefix size, so the two kinds of entries are distinguishable across the full word range. Looking up the following row still uses the original boundary. Replacing the same row again saves that same boundary and updates the index directly.

[Appends and truncations](tests/interleaved.draft) preserve these offsets. The reverse index starts at the checked word bound and grows toward the payload. Each push writes one new entry. Truncation changes the live row count without moving the remaining entries. A range loan shifts the starting row. When copying or nesting a table, the runtime can [copy](../../process/readme.md#grow-a-working-set) contiguous payloads in bulk and reuse matching index offsets. For fixed positions or redirected rows, it gathers only the live payloads and writes a compact index in the destination when needed.

Each internal event is a line of three decimal integers. The first integer selects the operation. The remaining two give identities, binding tokens or counts. Binding zero represents an owner in transit.

| Code | Check |
|---|---|
| 0, 1, 11, 12 | Budget in blocks, function entry, exit and call |
| 2, 17 | Create a scalar vector or a record vector |
| 3, 4, 5, 6 | Bind, move, read and release or transfer |
| 7, 8, 9 | Save the incoming state, switch arms and compare exits |
| 10 | Check that a binding can leave scope |
| 13, 14 | Save and compare loop state |
| 15, 16 | Open and close a read loan |

The checker accepts up to 1 MiB of events. It returns three little-endian words giving status, event index and peak blocks. The driver reports the enclosing function and source operation for ownership errors.

Run `.build/collections "$p"` for the [focused tests](tests/run.draft) or `.build/test "$c" process tools` for the [process and relocated-tool suites](../../../tests/run.draft).

The [packed table tests](tests/packed.draft) check the exact heap budget and reject one byte less. They run a second time with guards that reject resizing an occupied slot or copying within a slot. The [append test](tests/append.draft) fills two 2,048-row tables, extends one with a batch of 128 rows, verifies every row and checks refusal at the limit.
