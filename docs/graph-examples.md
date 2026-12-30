# Apace 0 · Worked examples

These are design fixtures for the [program graph](graph.md). The two source blocks are complete input files for the proposed subset. The [execution cases](execution-examples.md#lowering-a-guard) trace the planner through individual blocks. The [change cases](change-examples.md) test differences in behavior and guarantees.

## Planning a write

The buffer has `size` bytes and the cursor has advanced by `sent`. Given a proposed write of `count` bytes, return the new cursor if it fits. An oversized request returns `none`. An empty request succeeds, even at the end of the buffer. Planning has no effect on the actual stream.

```lisp
(apace 0)

(fn @027378efb0544b6e8ab934f4ae56f098
  (label plan_write)
  (export plan_write)
  (contract
    (in (size u8) (sent u8) (count u8))
    (out (option u8))
    (require (le sent size))
    (ensure (eq result
      (if (le (sum sent count) size)
        (some (add sent count))
        none))))
  (body
    (use step @5437a6b4c7da4297a4812cd11e503825)
    (if (gt count (sub size sent))
      none
      (call step size sent count))))

(fn @5437a6b4c7da4297a4812cd11e503825
  (label advance)
  (export)
  (contract
    (in (size u8) (sent u8) (count u8))
    (out (option u8))
    (require (le sent size))
    (ensure (eq result
      (if (le (sum sent count) size)
        (some (add sent count))
        none))))
  (body
    (if (gt count (sub size sent))
      none
      (some (add sent count)))))
```

### Reading the notation

- `(export)` marks a private definition. The other form declares an external name. Calls bind by local `use` entries. An entry names a function ID in this snapshot. Use positional arguments in declaration order. Reject unknown or duplicate bindings and shadowing.
- A `contract` gives ordered inputs, output, precondition and postcondition. The special name `result` denotes the returned value in the postcondition. Every permitted input must produce a value satisfying it. Calling a function outside its precondition is an error at the call site.
- A `body` contains zero or more bindings followed by one result expression. All arguments evaluate left to right. An `if` evaluates the condition, then only the selected arm. Both arms must have the same type. `and` and `or` short-circuit left to right.
- `u8` ranges from 0 through 255. `add` and `sub` must stay in range on every executed path. A contract can compare a mathematical `sum` with a byte by its numeric value. This lets the specification consider 255 + 1 without executing an overflowing byte addition. The literals in these examples [resolve to bytes](types.md#local-type-checking).
- `le`, `gt` and `ge` have their usual numeric meanings. `eq` compares values, including the tag and any payload of an option. `none` takes its type from context. `some` wraps a value.

### One call, two kinds of dependency

The compiler resolves `step` to the helper once per body. The caller's false branch establishes `count ≤ size − sent` before the call. The helper currently requires only `sent ≤ size` and promises to handle an excessive count. This difference is what makes either guard removable.

For a request of four bytes with three remaining, the caller returns `none` before reaching the call. For a request of exactly three, both functions allow the write. With `size = 255`, `sent = 255` and `count = 1`, the result is `none` and neither byte addition executes.

## Two edits against the same snapshot

Here is the context for an agent allowed to replace the caller's body. The compiler binds `s0` to the base snapshot, `caller` to the ID of `plan_write` and `helper` to the ID of `advance`. It sends the shared contract once under the local name `k`. The helper's implementation stays out of context.

```lisp
(focus s0
  (task remove_guard)
  (mode develop)
  (write caller body)
  (preserve exports)
  (share k
    (contract
      (in (size u8) (sent u8) (count u8))
      (out (option u8))
      (require (le sent size))
      (ensure (eq result
        (if (le (sum sent count) size)
          (some (add sent count))
          none)))))
  (def caller plan_write k
    (body
      (use step helper)
      (if (gt count (sub size sent))
        none
        (call step size sent count))))
  (def helper advance k))
```

Each `set` names a handle and supplies a complete replacement part. The expected old value comes from `s0`. The compiler expands `helper` in the `use` entry to its original ID. The local spelling `step` remains part of the body.

**A** removes the caller's guard. The original helper still returns `none` for an oversized request.

```lisp
(change s0
  (set caller
    (body
      (use step helper)
      (call step size sent count))))
```

**B** works against the same base under [`simplify_planning`](changes.md#scope-and-intent). The task covers the private helper's contract and body and protects the same exports as A's task. The helper's new precondition first establishes that subtraction is in range, then requires the caller to have checked the length. Every caller must satisfy this restriction. The agent needs no separate approval for it.

```lisp
(change s0
  (set helper
    (contract
      (in (size u8) (sent u8) (count u8))
      (out (option u8))
      (require (and (le sent size) (le count (sub size sent))))
      (ensure (eq result (some (add sent count))))))
  (set helper
    (body (some (add sent count)))))
```

The edits write different parts of different functions. Their interaction is visible at the call. Whether A or B arrives first, the second proposal has to be checked against the other one's changes. The check should be able to explain the failure in terms of one input.

```text
Cannot accept both changes
  plan_write calls advance
  size 6   sent 3   count 4
  advance requires count ≤ size − sent
  the caller permits 4 bytes with only 3 remaining
```

For a finite reference check, enumerate `size` from 0 to 255, `sent` from 0 to `size` and `count` from 0 to 255. Compare the public result with the mathematical sum when it fits and `none` otherwise. Stop an invalid call before evaluating its body. The original, A alone and B alone should each satisfy the public contract on all 8,421,376 triples. A and B together should violate the helper's precondition on 5,592,320 triples. These are expectations for this finite example only.

## Reading Apace's own IDs

The source reader has consumed an `@` and isolated exactly 32 bytes up to a token boundary. It still has to decide whether each byte is a decimal digit or a lowercase hexadecimal letter. This second file tests local iteration without introducing pointers, allocation or recursion.

```lisp
(apace 0)

(fn @6a48f56f59224688b73f3dc936ba6a56
  (label valid_id_digits)
  (export)
  (contract
    (in (digits (array u8 32)))
    (out bool)
    (require true)
    (ensure (eq result
      (all (c digits)
        (or (between c 48 57) (between c 97 102))))))
  (body
    (fold (valid true) (c digits)
      (and valid
        (or (between c 48 57) (between c 97 102))))))
```

`between` includes both endpoints. The contract's `all` quantifies over the supplied elements. The body's `fold` starts with `valid = true`, visits the array in index order and passes the result of each iteration to the next as `valid`. The final value is the result. The accumulator must keep the same type. Both local names cease to exist when the fold ends.

The [bounded iteration rules](execution.md#bounded-iteration) expand this `fold` into a loop with an index and a boolean accumulator. Only the function has a permanent ID. A later compiler can assign entirely different block and value numbers.

The byte predicate has just 256 possible inputs. The complete array has 256 raised to the 32nd power. Check the byte cases and the rule for carrying the accumulator separately. A checker that only supports enumerating whole arrays should report an unresolved claim when it runs out of budget.

## Acceptance cases

| Change | Required result |
|---|---|
| Rename the helper's label to `next_offset` | Resolve the original caller without editing it. Refresh the displayed name. |
| Move the helper to its own file and reformat | Reconstruct the same canonical snapshot. |
| Delete the helper and add a namesake with a fresh ID | Report the missing target at `step`. |
| Duplicate a definition with its ID intact | Reject the duplicate, regardless of file order. |
| Replace the caller's `gt` with `ge` | Reject. With `6, 3, 3` the caller must return `some(6)`. |
| Apply A or B alone, then the other | Accept the first and reject the second in both orders. Keep the first accepted snapshot. |
| Rename the helper while A is being checked | Retry against the renamed snapshot and accept both changes. |
| Submit B using A's permission to edit only the caller's body | Reject the out-of-scope writes. |
| Another edit already changed the caller's body | Accept A as redundant if the expanded bodies match. Otherwise report a conflict. |
| Add a new unguarded caller before B arrives | Find the new call and reject B even if the original caller is unchanged. |
| Keep a single caller guard and use B's helper under `simplify_planning` | Accept after checking all callers and protected behavior. No additional approval. |
| Protect `advance` as a private boundary and try B again | Reject the lost input `6, 3, 4` even though the caller never passes it. |
| Add a direct or indirect call back to the caller from the helper | Reject the cycle in this subset. |
| Check the three IDs above | All pass. Replacing any digit with `A` or `g` fails. Reject wrong lengths before entering the fold. |
| Discard indexes and cached evidence | A fresh check gives the same result as a warm check under the same rules and sufficient budget. |
