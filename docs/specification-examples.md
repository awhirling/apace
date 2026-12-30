# Apace 0 · Specification and proof cases

These cases exercise [specification expressions](specifications.md) and [proof replay](verification.md). The source file targets the general language. The remaining blocks are a body replacement and messages exchanged with the checker.

## Planning space for sections

A small emitter has up to 255 bytes of output space. Its sections have individual byte lengths. `encoded_size` returns their exact combined size when representable. `can_emit` decides whether they fit a particular budget. An empty list and a list of empty sections both fit even when the budget is zero.

```lisp
(apace 0)

(spec @13dcb2c437724ed9a2835d25739fd845
  (label space_needed)
  (signature (in (parts (slice u8))) (out integer))
  (formula (total (size parts) size)))

(spec @28190bfd7a1f46e49771377047b06e64
  (label correct_decision)
  (signature
    (in (parts (slice u8)) (capacity u8) (answer bool))
    (out bool))
  (formula
    (eq answer (le (apply @13dcb2c437724ed9a2835d25739fd845 parts) capacity))))

(fn @9e931b632c9d44e5b2e4f568dcc1ad2b
  (label encoded_size)
  (export encoded_size)
  (contract
    (in (parts (slice u8)))
    (out (option u8))
    (require true)
    (ensure
      (let needed (apply @13dcb2c437724ed9a2835d25739fd845 parts)
        (match result
          (none (not (fits u8 needed)))
          ((some n) (eq n needed))))))
  (body
    (loop (used 0) (part parts)
      (if (gt part (sub 255 used))
        (stop none)
        (next (add used part)))
      (finish (some used)))))

(fn @c35e7269c5f74deaa6189e5029d5df13
  (label can_emit)
  (export can_emit)
  (contract
    (in (parts (slice u8)) (capacity u8))
    (out bool)
    (require true)
    (ensure (apply @28190bfd7a1f46e49771377047b06e64 parts capacity result)))
  (body
    (use measure @9e931b632c9d44e5b2e4f568dcc1ad2b)
    (match (call measure parts)
      (none false)
      ((some n) (le n capacity)))))
```

The two guarantees share one mathematical calculation. Only the second implementation calls the first. A capacity of 255 can be filled exactly. No byte value is reserved for failure.

| Section lengths | Capacity | Space needed | `encoded_size` | `can_emit` |
|---|---|---|---|---|
| `[]` | 0 | 0 | `some(0)` | true |
| `[0, 0]` | 0 | 0 | `some(0)` | true |
| `[3, 4]` | 6 | 7 | `some(7)` | false |
| `[3, 4]` | 7 | 7 | `some(7)` | true |
| `[255, 0]` | 255 | 255 | `some(255)` | true |
| `[255, 1]` | 255 | 256 | `none` | false |
| `[200, 100, 0]` | 255 | 300 | `none` | false |

## What can be proved automatically

Both formulas are total. Every term is a byte and every slice has a finite length. The maximum possible total is `255 × 4,294,967,295 = 1,095,216,660,225`. A general evaluator can use an unsigned 40-bit magnitude for this particular sum. The comparison and boolean equality are defined even on the wrong answer.

Let `P(k)` be the sum of the first `k` lengths and `N` be the number of sections. Splitting the sum gives `P(0) = 0`, `P(k + 1) = P(k) + parts[k]` for `k < N` and `P(N) = space_needed(parts)`. All terms are nonnegative, so `P(k) ≤ P(N)`. These are facts to derive from `total` and the element type.

For `encoded_size` try `used = P(k)` at the loop header.

1. **Entry.** Both sides are zero.
2. **Guard.** The byte type proves `used ≤ 255`. Subtraction is defined.
3. **Update.** The false guard gives `used + part ≤ 255` mathematically. Addition fits and the prefix step restores the invariant.
4. **Early stop.** The true guard gives `P(k + 1) > 255`. The remaining terms cannot lower the total. Only `none` satisfies the guarantee.
5. **Exhaustion.** The byte `used` equals the complete sum. Only `some(used)` satisfies the guarantee.

At `can_emit` the call has no precondition to discharge beyond `true`. A missing size implies a total above 255 because the sum is nonnegative. Every capacity is at most 255. A present size equals the exact total, so the comparison gives the required answer. This reasoning needs the checked contract of `encoded_size` and the definitions of the two formulas. It can survive a replacement of the callee's body.

## Repairing a proof

Replace only the body of `can_emit`. This version can stop as soon as the next section exceeds the actual budget.

```lisp
(body
  (loop (remaining capacity) (part parts)
    (if (gt part remaining)
      (stop false)
      (next (sub remaining part)))
    (finish true)))
```

The guard proves subtraction safe. Suppose the checker cannot yet connect the decreasing budget with the increasing prefix. Here `planner` and `needed` are focus handles for `can_emit` and `space_needed` in the candidate. `k` is the header cursor. This response shows the exhaustion goal and groups the other blocked exit with it.

```lisp
(claim budget_loop
  (snapshot candidate)
  (target planner body)
  (path finish)
  (status unknown)
  (reason missing_invariant)
  (header (k u32) (remaining u8) (parts (slice u8)) (capacity u8))
  (fact exhausted (eq k (len parts)))
  (goal (le (apply needed parts) capacity))
  (also_blocked early_stop))
```

The exhaustion fact belongs to this exit only. Suppose the agent first suggests `(le remaining capacity)`. This holds initially and after subtraction. At the exit it still allows `parts = [3]`, `capacity = 2`, `remaining = 0` and `k = 1`. These values satisfy the proposed invariant and falsify the exit goal. The actual loop stops on 3. Return the missing relation to the agent. Reporting a program failure here would be incorrect.

One stronger hint covers both exits.

```lisp
(hint 0
  (for budget_loop)
  (invariant
    (eq (sum remaining (apply needed (slice parts 0 k))) capacity)))
```

At every header the loop supplies `0 ≤ k ≤ N`, so the slice is defined. Check the following steps with exact arithmetic after justifying the machine subtraction.

| Site | Replay |
|---|---|
| Entry | `capacity + P(0) = capacity`. |
| Update with length `x ≤ remaining` | `(remaining − x) + (P(k) + x) = capacity`. |
| Stop with `x > remaining` | `P(N) ≥ P(k) + x > P(k) + remaining = capacity`. Return false. |
| Finish | `P(N) = capacity − remaining ≤ capacity`. Return true. |

The guarantee determines a unique boolean for every input. Both valid bodies therefore agree under [exact preservation](changes.md#what-preservation-means). No contract change or additional approval is needed for this authorized body edit. Retain the checked derivation, including the dependency on `space_needed`. The hint by itself proves nothing.

Change the guard to `(ge part remaining)`. The exact fit `[3, 4]` at capacity 7 now returns false. Replay from entry to distinguish this reachable failure from the hypothetical header above. Neither a new invariant nor a larger search budget can make that answer correct.

## Editing a shared definition

Keep both function records untouched. In `correct_decision`, change the formula to permit either answer when capacity is zero. The body still returns true for `[]` at capacity 0. The hypothetical answer false is newly allowed there. This single witness refutes preservation under all three [pure policies](changes.md#choosing-a-rule), even if an observer ignores the answer.

Now restore the formula and change only `space_needed` to add one to the total. Recheck `encoded_size` directly and `can_emit` through `correct_decision`. On `[]` the former returns `some(0)` while its new contract demands `some(1)`. At capacity zero the latter returns true while its new contract demands false. Neither a cached check keyed only by contract text nor a comparison resolving both sides against the candidate is sound.

| Situation | Expected handling |
|---|---|
| Only a body is writable | Reject an attempted formula replacement as out of scope. |
| Replace the total with an equivalent sum adding exact zero | Recheck uses. With authority and evidence, Develop needs no new decision. Strict groups the protected contract rewrites. |
| A standing observer uses the old `space_needed` | Evaluate that retained version on both sides. A missing old definition blocks replay. |
| An exception relied on the old contract and a nested formula changed at the head | Report a stale starting premise before applying the exception. |
| Rename only the label `space_needed` | Preserve ID resolution. Reuse evidence independent of the label. |
| Use a previous loop hint after its header bindings changed | Discard stale handles. Reissue the goal in the new context. |

## Conformance cases

Run the two bodies against an independent mathematical sum on every byte sequence of length zero through two and all 256 capacities. There are 65,793 sequences and 16,843,008 decisions per implementation. Exactly 2,862,208 decisions should be true. For two bytes, 32,896 sums fit and 32,640 do not. Compare each answer individually. For the invariant step, cover all 256 possible budgets and all 256 next lengths. The prefix decomposition and induction arguments are still needed for longer sequences.

| Expression or edit | Required result |
|---|---|
| `(implies false (eq (div 1 0) 0))` | True. Skip the consequent. An ill-typed consequent is still rejected. |
| `(any (i (range 2)) (eq (div 1 (sub 1 i)) 1))` | Fault at 1 despite the witness at 0. |
| `(total (i (range 0)) (div 1 0))` | Exact zero. No term runs. |
| `(total (i (range 3)) (difference 1 i))` | Exact zero with partial sums 1, 1 and 0. A monotone prefix rule would be unsound. |
| `(fits u64 (integer 18446744073709551616))` | False. The exact literal is valid. |
| `(remainder (i8 -7) 3)` | Exactly −1. A zero divisor faults. |
| `(integer (add 255 1))` | Fault before lifting. |
| Ignore an argument whose expression divides by zero | Fault before entering the formula. |
| A formula reads index 0 of an arbitrary slice without a guard | Reject totality with the empty slice, even if every current application passes a nonempty one. |
| Claim that a total predicate returning false is a theorem | Reject the inference. Its value is defined and false. |
| Insert a cycle under `(implies false ...)`, apply an executable ID or use `apply` in a function body | Reject structurally. |
| Try to use an exact sum as an array index, loop bound or exported result | Reject the type. |
| Offer `(gt remaining 0)` as a loop invariant | Entry fails at capacity zero. Discard the hint and keep checking the program. |
| Supply a proof about the actual boolean result for a goal quantified over both possible results | Reject the coverage. |
| Stop after testing only two-byte sources | Retain the bounded result. Leave the unrestricted claim open without a general argument. |
