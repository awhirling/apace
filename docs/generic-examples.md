# Apace 0 · Generic cases

Design fixtures for [generics](generics.md). This file targets the general language. The example gives a compiler a table of names and a service a table of byte values using the same operation.

## Lookup and insertion

`intern` returns an immutable table together with the first index of a requested value. If the value is absent, append it once. If it is absent and the table is full, return `none`. Existing entries keep their indexes, including duplicates. The input table must already fit the caller's limit.

```lisp
(apace 0)

(type @14fbb496bfdb4035b87e35e3002211c7
  (label indexed)
  (shape
    (params t)
    (record (items (slice (param t))) (index u32))))

(spec @19fa5bb9514346289fd53193a898efc1
  (label first_at)
  (signature
    (params t)
    (in (xs (slice (param t))) (key (param t)) (pos u32))
    (out bool))
  (formula
    (and (gt (len xs) pos)
      (and (eq (at xs pos) key)
        (all (j (range pos)) (not (eq (at xs j) key)))))))

(fn @57ca77da77114b72aa3f44704c80f681
  (label lookup)
  (export)
  (contract
    (params t)
    (in (xs (slice (param t))) (key (param t)))
    (out (option u32))
    (require true)
    (ensure
      (match result
        (none (all (v xs) (not (eq v key))))
        ((some i)
          (apply (of @19fa5bb9514346289fd53193a898efc1 (param t)) xs key i)))))
  (body
    (loop (pos (u32 0)) (v xs)
      (if (eq v key)
        (stop (some pos))
        (next (add pos 1)))
      (finish none))))

(fn @8d299476f3cc4543a2312670e0c24e02
  (label intern)
  (export intern)
  (contract
    (params t)
    (in (xs (slice (param t))) (key (param t)) (room u32))
    (out (option (of @14fbb496bfdb4035b87e35e3002211c7 (param t))))
    (require (le (len xs) room))
    (ensure
      (let absent (not (any (v xs) (eq v key)))
        (match result
          (none (and absent (eq (len xs) room)))
          ((some hit)
            (let ys (field hit items)
              (and
                (apply (of @19fa5bb9514346289fd53193a898efc1 (param t))
                  ys key (field hit index))
                (if absent
                  (and (le (len ys) room)
                    (and (eq (len ys) (sum (len xs) 1))
                      (eq (slice ys (u32 0) (len xs)) xs)))
                  (eq ys xs)))))))))
  (body
    (use find (of @57ca77da77114b72aa3f44704c80f681 (param t)))
    (match (call find xs key)
      ((some i)
        (some (make (of @14fbb496bfdb4035b87e35e3002211c7 (param t))
          (items xs) (index i))))
      (none
        (unpack (draft added) (push (edit xs room) key)
          (if added
            (some (make (of @14fbb496bfdb4035b87e35e3002211c7 (param t))
              (items (freeze draft)) (index (len xs))))
            (discard draft none)))))))
```

The ID of `indexed` distinguishes this answer from an unrelated record with identical fields. The argument determines the type of the elements in `items`. The index is always `u32`.

### Why the promise holds

- **Formula.** For every `pos`, including the largest `u32`, test `pos < len(xs)` before reading. Every `j` in the range then fits. Moving the first access outside that guard would fault on a hypothetical index even if the implementation never returned it.
- **Lookup.** At each loop header, `pos` is the number of elements consumed and none of those elements equals the key. The empty prefix establishes both facts. A match provides the first index. On a miss, `pos < len(xs)` proves the increment fits and extends the invariant. Exhaustion proves absence.
- **Existing key.** Return the original table and first index. Check this path even at full capacity. The result needs no new vector.
- **New key.** The requirement proves `edit` is defined. The push succeeds exactly when `len(xs) < room`. The old prefix and the first occurrence of the key at the last position determine the new table uniquely. Freeze on success and discard on refusal. Either way the original slice remains usable.
- **Total guarantee.** Check `first_at` on the proposed output table. Its guard handles an arbitrary index. Check the length equation using a mathematical sum before slicing the prefix. No argument about what the body actually returns is needed to establish definedness.
- **Inhabited domain.** For any element type, take an arbitrary element as the key, the empty table and room zero. This witnesses a legal refusal even for a type with only one value.

Only equality on elements was used. A byte comparison and a full comparison of two slices implement the same proof step with different costs.

## Two concrete entries

These are closed root references for an evaluator or build request. The surrounding deployment supplies the entry bindings.

```lisp
(of @8d299476f3cc4543a2312670e0c24e02 u8)
(of @8d299476f3cc4543a2312670e0c24e02 (slice u8))
```

In this table quoted names stand for byte slices. They use no text encoding or normalization feature of the language. A successful answer is displayed as `(items, index)`.

| Table | Key | Room | Answer |
|---|---|---:|---|
| `[]` | `0` | 0 | `none` |
| `[7, 2, 7]` | `7` | 3 | `([7, 2, 7], 0)` |
| `[7, 2, 7]` | `9` | 3 | `none` |
| `[7, 2, 7]` | `9` | 4 | `([7, 2, 7, 9], 3)` |
| `[7, 2, 7]` | `7` | 2 | `outside_domain`, even though the key is present |
| `["a", "ab"]` | `"ab"` from another allocation | 2 | `(["a", "ab"], 1)` |
| `["a", "ab"]` | `""` | 3 | `(["a", "ab", ""], 2)` |

For these roots expect two closed `intern` references, two `lookup` references, two `indexed` shapes and two `first_at` applications by type, before inlining or removal of checks. Both contracts share the same formula instance at each type. A third caller of the byte operation adds no new specialization. Reverse discovery order and compare the emitted images under the same build settings.

The byte entry has one byte per element in a packed table. The name entry stores slices. Four names can retain four large input allocations, even when each visible name has one byte. A bound of four entries establishes neither a bound of four retained bytes nor a fixed cost per equality test. Supply [storage and work bounds](environments.md#accounting-for-memory) for that entry separately.

### Finite reference check

Use `{0, 1, 255}` for bytes and `{"", "a", "ab"}` for names. For each alphabet, enumerate tables of length zero through four with repetition, every key and each room from the table length through four. Start the oracle with the first matching index. Only on a miss consult room. Check the original input on every return.

Expect **537 calls per alphabet**. There are 366 existing keys, 78 insertions and 93 refusals. For each call also try hypothetical results. Use `none` and every table over the same alphabet of length zero through four paired with each index in `{0, 1, 2, 3, 4, 4294967295}`. The guarantee must be defined on all 727 candidates and true on exactly the oracle answer. These checks exercise the formulas. The general argument above covers other lengths and element types.

## Changes that distinguish the rules

**Wrong tie break.** Change both the implementation and the guarantee to choose the last match. The two may agree with each other. Exact preservation still fails on `[7, 2, 7]` with key 7 and room 3. An agent gets a concrete witness for the shared edit. Check every protected caller under its own rule.

**One shared repair.** Delete the first guard in `first_at` and rely on callers to supply `pos < len(xs)`. Reject the formula. Specifications have to work on all typed arguments. Restore the guard once and recheck both contracts. No generated copy needs an edit.

### Five ways to compare three keys

Suppose a generic function on three elements always returns `false`. Change it to return `true` when all three are pairwise unequal, and change its contract accordingly. The only observations are [element equalities](generics.md#small-proofs-by-equality).

| Grouping of inputs | Byte witness | Boolean triples with this pattern | New result |
|---|---|---:|---|
| All equal | `0 0 0` | 2 | `false` |
| Only first and second equal | `0 0 1` | 2 | `false` |
| Only first and third equal | `0 1 0` | 2 | `false` |
| Only second and third equal | `0 1 1` | 2 | `false` |
| All different | `0 1 2` | 0 | `true` |

To check coverage, first compare the first two keys. If they agree, the third either joins their group or starts a new one. If they differ, the third matches the first, matches the second or differs from both. Every boolean call agrees across revisions. The last row refutes exact preservation of the generic function. A service using only the boolean entry would miss the change.

### Structural and build cases

Use short handles for fixture IDs. `box` is a one-field generic record carrying its parameter, `token` is a record containing only a `u32` with one unused type parameter, and `unit` is a variant with one payload-free tag.

| Case | Required decision |
|---|---|
| `(of box (of box u8))` | Accept. The inner instance has a byte field and the outer has a box field. |
| `(of box)`, `(of box u8 u8)`, bare `box` or `(of unit u8)` | Reject wrong argument counts. |
| `(of box (pair u8 (vector u8)))` or `(of box integer)` | Reject the nonordinary argument before constructing a layout. |
| Treat `(of token u8)` as `(of token bool)` | Reject even though the parameters affect no fields. |
| Use `(param t)` without its binder, repeat a parameter or apply the ID of `lookup` as a type | Reject during resolution, including in unused source. |
| Compare `a` and `b` from independent parameters | Reject in the generic body even if the only caller supplies `u8` twice. |
| Use `(params a b)` and pass `(param b)` then `(param a)` at a nested reference | At arguments `u8, bool` the callee sees `bool, u8`. |
| Require two unequal elements of one parameter type | Refute the nonempty-domain claim at `unit`. |
| A generic private helper consumes a vector input and returns an equal fresh vector | Reject the violation of `same` independently of element equality. |
| Forward a post of `(of token u8)` to a slot for `(of token bool)` | Reject the slot mapping even when layouts match. |
| Define `box` with a field `(of box (slice (param t)))` | Reject the explicit type cycle before expansion. Reject static argument growth on recursive calls and formulas too. Resume edges can never close a cycle. |
| A new entry needs a record layout too large for the target | Report the closed reference and layout failure. Keep independent source evidence and other viable builds. |
| Tighten a referenced shape while leaving a public generic signature's text alone | Recheck the resolved interface. A changed protected shape requires authorized evolution. |
