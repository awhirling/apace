# Apace 0 · Type cases

These two complete source files exercise the [type system](types.md) in the general compiler. Keep the [seed fixtures](bootstrap-cases.md) separate.

## Reading a length-prefixed field

At a byte cursor, read a one-byte length and exactly that many payload bytes. Return the payload's starting offset and its contents together. The cursor may be exactly at the end. A length of zero still consumes the prefix.

```lisp
(apace 0)

(type @19a46fa1eeb5475d83dc113317f41265
  (label chunk)
  (shape (record (offset u32) (bytes (slice u8)))))

(type @42ac67bae0b04932862602c02f0b6b78
  (label read_outcome)
  (shape (variant
    (at_end)
    (truncated)
    (complete @19a46fa1eeb5475d83dc113317f41265))))

(fn @7ce51b4655c344e78502372fc457171f
  (label read_chunk)
  (export read_chunk)
  (contract
    (in (src (slice u8)) (pos u32))
    (out @42ac67bae0b04932862602c02f0b6b78)
    (require (le pos (len src)))
    (ensure
      (if (eq pos (len src))
        (eq result (tag @42ac67bae0b04932862602c02f0b6b78 at_end))
        (let start (add pos 1)
          (let size (at src pos)
            (if (gt (sum start size) (len src))
              (eq result (tag @42ac67bae0b04932862602c02f0b6b78 truncated))
              (match result
                (at_end false)
                (truncated false)
                ((complete part)
                  (let data_bytes (field part bytes)
                    (and (eq (field part offset) start)
                      (and (eq (len data_bytes) (convert u32 size))
                        (all (i (range (len data_bytes)))
                          (eq (at data_bytes i) (at src (add start i)))))))))))))))
  (body
    (if (eq pos (len src))
      (tag @42ac67bae0b04932862602c02f0b6b78 at_end)
      (let start (add pos 1)
        (let count (convert u32 (at src pos))
          (if (gt count (sub (len src) start))
            (tag @42ac67bae0b04932862602c02f0b6b78 truncated)
            (tag @42ac67bae0b04932862602c02f0b6b78 complete
              (make @19a46fa1eeb5475d83dc113317f41265
                (offset start)
                (bytes (slice src start count))))))))))

(fn @ba052b80e7b74813bcfd40854c02499e
  (label save_chunk)
  (export)
  (contract
    (in (table (buffer @19a46fa1eeb5475d83dc113317f41265))
        (slot u32)
        (item @19a46fa1eeb5475d83dc113317f41265))
    (out (same table))
    (require (gt (len table) slot))
    (ensure
      (all (i (range (len table)))
        (eq (load result i)
          (if (eq i slot) item (load table i))))))
  (body
    (store table slot item)))
```

An agent in focus can use three handles for the reader, the record and the variant. The saved source expands the type handles as well as the function handles. Neither `chunk` nor `read_outcome` is a binding.

Suppose an agent deletes the `truncated` arm from the guarantee. With `reader`, `piece` and `outcome` bound to those IDs, one response can give it the complete repair context.

```lisp
(type_error missing_arm
  (target reader contract)
  (path ensure else body body else)
  (subject result outcome)
  (shape (variant (at_end) (truncated) (complete piece)))
  (missing (truncated))
  (expected bool))
```

Here the enclosing test already established that the field fits. Restoring `(truncated false)` rejects a wrong answer. Adding `(truncated true)` would type-check too, but would weaken what the reader promises. The [preservation check](changes.md#what-preservation-means) catches that separate mistake.

### Three different outcomes

| Source bytes | Position | Result |
|---|---|---|
| `[]` | 0 | `at_end` |
| `[0]` | 0 | `complete` with offset 1 and `[]` |
| `[0]` | 1 | `at_end` |
| `[2, 65]` | 0 | `truncated` |
| `[9, 2, 65, 66, 99]` | 1 | `complete` with offset 2 and `[65, 66]` |
| `[0]` | 2 | `outside_domain` |

On the nonempty path `pos < len(src)`, so `pos + 1` fits in `u32`. Converting a byte to `u32` always fits. The body compares the count with the space remaining. The contract can add the start and size exactly, even at the largest possible source length. At length 4,294,967,295 with the cursor on the last byte, a prefix of 1 must give `truncated`.

The checker must also evaluate the guarantee on wrong answers. For input `[1, 65]`, try `complete` with offset 1 and two bytes. The length test fails before `all`. Without that guard the predicate could read source index 2 and fault. With the guard, every enumerated `i` satisfies `start + i < len(src)`. The proof needs both the fit decision and the result length.

For a finite test, enumerate all byte arrays of length zero through two at each legal cursor and one past the legal domain. That gives 262,914 calls including 65,793 outside the domain. Independently decode the prefix with an unbounded end position. Also try each prefix 0 through 255 with exactly enough payload, one extra byte and, where possible, one missing byte. Vary the base offset and the bytes outside the selection.

### Saving a result

Use a two-element table initialized to two copies of the empty chunk at offset 1. Store the nonempty result above at slot 1. The result must still have the original record at slot 0. The changed record holds offset 2 and the two bytes `[65, 66]`. The input table in the guarantee still has the old slot 1.

Repeat with a borrowed `(view @19a46fa1eeb5475d83dc113317f41265)` over the second slot. A `load` at local index 0 reads the whole record. Index 1 faults. The loaded bytes may survive the borrow because they were ordinary immutable values already. Writing the table during that borrow is a static error. If storage is shared, retaining either record may keep its entire original source alive. Include that storage in the budget.

## Writing a word

Revisit the [bootstrap emitter](compiler-examples.md#writing-a-word) with the general language. The contract reconstructs the value by place. The loop extracts each byte by shifting and masking. The [standard library example](standard-library-examples.md#reading-and-writing-the-same-four-bytes) shares this reconstruction with a reader.

```lisp
(apace 0)

(fn @cff261d198b04aa5a8d3dcca98c9d814
  (label word_bytes)
  (export word_bytes)
  (contract
    (in (word u32))
    (out (array u8 4))
    (require true)
    (ensure
      (eq word
        (sum (at result 0)
          (sum (product (at result 1) (u32 256))
            (sum (product (at result 2) (u32 65536))
                 (product (at result 3) (u32 16777216))))))))
  (body
    (loop (out_bytes (fill u8 4 0)) (i (range 4))
      (next (put out_bytes i
        (convert u8 (band (shr word (mul i 8)) 255))))
      (finish out_bytes))))
```

The cursor and shift count are `u8`. The four counts are 0, 8, 16 and 24. The left operand of `band` fixes the mask at `u32`. Its low eight bits survive, so `convert` always fits. After `k` writes, the first `k` bytes reconstruct the low `8k` bits and the remaining bytes are zero. At four writes the reconstruction covers the whole word.

Check the [five reference words](compiler-examples.md#writing-a-word), every possible byte in each position and every single set bit. Removing the mask makes 256 fault on the first conversion. Shifting by `(mul i 16)` reaches an invalid count at index 2, even on input zero. Neither mutation may publish a partial answer.

## Conformance cases

Evaluate the expressions with no expected result type unless stated. Distinguish a static rejection, an execution fault and an ordinary negative answer.

| Input or change | Required outcome |
|---|---|
| `(try_convert u8 (u32 256))` | `none` of type `(option u8)` |
| `(convert u8 (u32 256))` | Fault. In an unselected arm it never runs. |
| `(try_convert u8 (add 255 1))` | Fault while evaluating the operand. |
| `(as u32 (u8 1))` or `(add (u32 255) (u8 1))` | Reject the incompatible types. |
| `(i8 -129)`, `(u64 18446744073709551616)` or `-0` | Reject the literal, even in an unselected arm. |
| `(div (i32 -7) 3)` and `(rem (i32 -7) 3)` | Return −2 and −1 respectively. |
| `(rem (i8 -128) -1)` or `(div 0 0)` | Fault on the quotient or zero divisor. |
| `(bits u32 (i32 -32))` | 4,294,967,264. Passing it to `word_bytes` gives `e0 ff ff ff`. |
| `(shl (u8 129) 1)` and `(shr (u64 9223372036854775808) 63)` | Return `u8` 2 and `u64` 1. |
| `(shr (u32 0) 32)` or `(at (fill u8 1 0) (u64 4294967296))` | Fault. Check the full count or index. |
| `(slice (slice (fill u16 4 7) 1 2) 2 0)` | Empty `(slice u16)`. Replacing the last 0 with 1 faults. |
| `(slice v 0 (len v))` on a view, or a record field of type `(buffer u8)` | Reject escaping access. |
| Return `none` for a truncated read, omit `truncated` in the match, or bind a payload for `at_end` | Reject each change during type checking. |
| Swap `offset` and `bytes` in the constructor, or omit one | Reject the field sequence. |
| Give `chunk` a field of type `(option read_outcome)` using the actual variant ID | Reject the cycle through `complete`. |
| Create another type with the exact fields of `chunk` and use it as `item` alone | Reject the store. Report both type IDs. |

## Edits against a running project

Start with the reader as an accepted export. In each row keep the original signature text. Repeat with clean and warm caches.

| Edit | Decision |
|---|---|
| Rename the label `chunk` | Refresh displays. Reuse checks that depend only on the shape. |
| Widen `offset` to `u64` and fix every constructor and read | Interface change. The path is `read_chunk.out → read_outcome.complete → chunk.offset`. A body grant cannot authorize it. |
| Add a tag and update every match | Still an interface change, even if the reader never returns that tag and the observer only counts bytes. |
| Change a private scratch record used only inside the reader | Recheck the affected uses and evidence together. Preserve the public result. No separate decision per field. |
| Change the meaning of a type used in an issued case after the task began | Report a stale premise on rebase. Do not reinterpret the case using the new declaration. |

To publish a wider offset, give the new record, containing variant and export fresh IDs. Reserve the new export with its full shapes and contract. Keep the old reader valid against its original guarantee. Migrating a table of saved chunks needs a separate check at a [handover boundary](concurrency.md#service-instances).
