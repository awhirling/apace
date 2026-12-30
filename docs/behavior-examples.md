# Apace 0 · Behavior cases

Design fixtures for [static behavior parameters](behavior.md). The complete source below targets the general language. The first three algorithms in the [entry list](#binding-the-same-comparison) use a threshold supplied at runtime. The fourth uses the same comparison to find the first maximum.

## Source

`select` returns positions so a caller can keep the original elements in place. `has_match` forwards its predicate to `select`. `transform` builds one output per input. `first_best` needs an ordering and accepts ties between distinct values. For a single position, [`find_first`](standard-library-examples.md#finding-a-delimiter) stops at the first hit.

```lisp
(apace 0)

(spec @055241f7efc449a3b6d3dbd0990d1171
  (label meets)
  (signature (in (a u8) (b u8)) (out bool))
  (formula (ge a b)))

(fn @7dd32ca96d13460fba598f70223e55c2
  (label at_least)
  (export)
  (contract
    (in (a u8) (b u8))
    (out bool)
    (require true)
    (ensure (eq result (apply @055241f7efc449a3b6d3dbd0990d1171 a b))))
  (body (not (gt b a))))

(spec @83f9be541ea946519e319daa71094744
  (label count_selected)
  (signature
    (params t c)
    (models (keep (in (param t) (param c)) (out bool)))
    (in (xs (slice (param t))) (context (param c)))
    (out integer))
  (formula
    (total (v xs) (if (apply (model keep) v context) 1 0))))

(fn @932a8e3e312346e5ae8821bf8d21fdfe
  (label select)
  (export select)
  (contract
    (params t c)
    (behaviors (keep (in (param t) (param c)) (out bool)))
    (in (xs (slice (param t))) (context (param c)))
    (out (slice u32))
    (require true)
    (ensure
      (and
        (eq (len result)
          (apply (with (of @83f9be541ea946519e319daa71094744 (param t) (param c))
                   (model keep)) xs context))
        (all (j (range (len result)))
          (let i (at result j)
            (and (gt (len xs) i)
              (and (apply (model keep) (at xs i) context)
                (or (eq j 0) (gt i (at result (sub j 1)))))))))))
  (body
    (loop (hits (vector u32 (len xs))) (i (range (len xs)))
      (if (call keep (at xs i) context)
        (unpack (updated added) (push hits i)
          (next updated))
        (next hits))
      (finish (freeze hits)))))

(fn @95958e28ddeb4b5ba63b1223a7207a8b
  (label first_best)
  (export first_best)
  (contract
    (params t)
    (behaviors (preferred (in (param t) (param t)) (out bool)))
    (laws
      (comparable (in (a (param t)) (b (param t)))
        (or (apply (model preferred) a b)
            (apply (model preferred) b a)))
      (transitive (in (a (param t)) (b (param t)) (c (param t)))
        (implies
          (and (apply (model preferred) a b)
               (apply (model preferred) b c))
          (apply (model preferred) a c))))
    (in (xs (slice (param t))))
    (out (option u32))
    (require true)
    (ensure
      (match result
        (none (eq (len xs) 0))
        ((some i)
          (and (gt (len xs) i)
            (let winner (at xs i)
              (and
                (all (v xs) (apply (model preferred) winner v))
                (all (j (range i))
                  (not (apply (model preferred) (at xs j) winner))))))))))
  (body
    (if (eq (len xs) 0)
      none
      (some
        (fold (best (u32 0)) (offset (range (sub (len xs) 1)))
          (let i (add offset 1)
            (if (call preferred (at xs best) (at xs i)) best i)))))))

(spec @97c88437cf814b129300996b7fa2287d
  (label no_longer)
  (signature (in (a (slice u8)) (b (slice u8))) (out bool))
  (formula (le (len a) (len b))))

(fn @ad646e808ea54d3fb574d2ef68aeadfe
  (label shorter_or_equal)
  (export)
  (contract
    (in (a (slice u8)) (b (slice u8)))
    (out bool)
    (require true)
    (ensure (eq result (apply @97c88437cf814b129300996b7fa2287d a b))))
  (body (le (len a) (len b))))

(fn @b7f9754b30ae451ba2cb8dcd6781cce7
  (label has_match)
  (export has_match)
  (contract
    (params t c)
    (behaviors (test (in (param t) (param c)) (out bool)))
    (in (xs (slice (param t))) (context (param c)))
    (out bool)
    (require true)
    (ensure (eq result (any (v xs) (apply (model test) v context)))))
  (body
    (use positions (with (of @932a8e3e312346e5ae8821bf8d21fdfe (param t) (param c))
                     (pass test)))
    (gt (len (call positions xs context)) 0)))

(fn @beb7b90cae4b4a2c8c6c9014b832919f
  (label transform)
  (export transform)
  (contract
    (params t c u)
    (behaviors (change (in (param t) (param c)) (out (param u))))
    (in (xs (slice (param t))) (context (param c)))
    (out (slice (param u)))
    (require true)
    (ensure
      (and (eq (len result) (len xs))
        (all (i (range (len xs)))
          (eq (at result i) (apply (model change) (at xs i) context))))))
  (body
    (loop (items (vector (param u) (len xs))) (v xs)
      (unpack (updated added) (push items (call change v context))
        (next updated))
      (finish (freeze items)))))
```

## Binding the same comparison

These are five closed references in the source snapshot. The first four use the implementation `at_least` and the specification `meets`. The last binds a different pair to the same ranking algorithm.

```lisp
(with (of @932a8e3e312346e5ae8821bf8d21fdfe u8 u8)
  (by @7dd32ca96d13460fba598f70223e55c2 @055241f7efc449a3b6d3dbd0990d1171))
(with (of @b7f9754b30ae451ba2cb8dcd6781cce7 u8 u8)
  (by @7dd32ca96d13460fba598f70223e55c2 @055241f7efc449a3b6d3dbd0990d1171))
(with (of @beb7b90cae4b4a2c8c6c9014b832919f u8 u8 bool)
  (by @7dd32ca96d13460fba598f70223e55c2 @055241f7efc449a3b6d3dbd0990d1171))
(with (of @95958e28ddeb4b5ba63b1223a7207a8b u8)
  (by @7dd32ca96d13460fba598f70223e55c2 @055241f7efc449a3b6d3dbd0990d1171))
(with (of @95958e28ddeb4b5ba63b1223a7207a8b (slice u8))
  (by @ad646e808ea54d3fb574d2ef68aeadfe @97c88437cf814b129300996b7fa2287d))
```

| Entry | Inputs | Answer |
|---|---|---|
| `select` | `[3, 8, 5, 8]` and minimum 5 | `[1, 2, 3]` |
| `has_match` | Same scores and minimum 9 | `false` |
| `transform` | Same scores and minimum 5 | `[false, true, true, true]` |
| `first_best` on bytes | Same scores | `some 1` |
| `first_best` on byte slices | `["ab", "x", "y"]` | `some 1` |

Quoted names stand for byte slices. Distinct one-byte names tie under `no_longer`. On an empty input the entries give an empty slice, false, an empty slice, `none` and `none` respectively. Changing minimum 5 to 8 changes the first answer to `[1, 3]` with the same binding and code.

For the byte provider, `not (b > a)` and `a ≥ b` agree on all 65,536 pairs. Its guarantee fixes the result exactly. The name provider compares two `u32` lengths. Neither needs a precondition. Both comparisons are total preorders. To prove the name laws, use the ordinary order on lengths. No assumption about byte contents or equality of names is needed.

## Checking the algorithms

### Filtering and forwarding

After processing `k` items, the vector holds precisely the selected positions below `k` in increasing order. Its length is at most `k`. Before a push, `k < len(xs)` proves that the push fits. The code unpacks the returned owner. The proof establishes `added` even though the algorithm never branches on it.

The guarantee checks the number of matches, membership of every returned position and strict increase. Together they force the unique sequence. If strict increase were dropped, `[1, 1, 1]` would pass the first score case. If the count were dropped, an empty output would always pass. A hypothetical position outside the input fails before any access at that position. The first iteration skips the subtraction at zero.

`count_selected` takes just the model. Its mathematical total counts all matches. The `has_match` binding forwards both halves. Its guarantee follows because the total is positive precisely when some term is one. A replacement that stops on the first hit can preserve the result for every predicate. Verify the smaller work and storage claims separately.

### Transforming values

After `k` inputs, `items` contains exactly `k` outputs. Output `j` is the model applied to input `j` and the same context. This invariant proves the next push fits as well as the value guarantee. Check lengths before indexing a hypothetical result. A model returning a slice can retain backing from an input. Budget that storage using the [concrete result type](environments.md#accounting-for-memory).

### Choosing the first winner

Write `R(a, b)` for “a ranks at least as high as b”. Comparability includes the case `a = b`, giving reflexivity. Two-way agreement represents a tie. Requiring equal values on a tie would exclude the name example.

On a nonempty input the initial winner is position zero. Before examining the next position the current winner ranks at least as high as every processed element, and no earlier position ranks at least as high as the winner.

- If the current winner outranks or ties the new item, keep it. The invariant extends immediately.
- Otherwise comparability makes the new item rank above the old winner. Transitivity makes it rank at least as high as the entire prefix. If any previous element ranked at least as high as the new item, the old winner would too by transitivity. That contradicts the failed comparison. Replace the winner.

The empty path never subtracts one. Otherwise the fold visits precisely the remaining positions. For length `n` it makes `n − 1` provider calls. The guarantee checks bounds before reading a proposed winner and covers all earlier positions. The same laws support a stable sort that takes from the left run on ties. A sort also owes proofs of order, permutation and stability.

## Counterexamples

**A filter that cannot rank.** On three values, let `R` accept equal pairs and the pairs `(0,1)`, `(1,2)` and `(2,0)`. Filtering `[0, 1, 2]` with context 1 produces `[0, 1]`. The relation is comparable. Transitivity fails on `0, 1, 2`. Reject its binding to `first_best` even if the only caller passes a singleton. On the full list no value outranks every other value.

**A lawful change that breaks a caller.** Replace `≥` by `≤` in a concrete binding, changing both the provider and model. Both satisfy the ranking laws. On `[3, 8, 5, 8]` the selected index changes from 1 to 0. A protected wrapper promising the first maximum fails. The abstract `first_best` contract still holds.

**The wrong tie break.** Update the winner whenever the new item ranks at least as high as the old winner. This returns 3 on the score case. Both 1 and 3 maximize the score. Only 1 satisfies the first-position requirement.

| Proposed edit or binding | Expected outcome |
|---|---|
| Bind the `≥` implementation to the `>` model | Refute agreement at equal values such as `5, 5`. |
| Preserve that implementation but change its guarantee to `true` | Refute the binding with a hypothetical wrong boolean. |
| Require a nonzero threshold at the provider | Reject even when one caller always passes 5. |
| Bind a turn, a function taking a view, or an operation returning an owner | Reject the provider signature. A model grants no additional authority. |
| Use `call` in a formula or pass a model in place of a behavior | Reject the wrong kind of reference. |
| Add both reflexivity and irreflexivity as laws | Refute consistency at a single value, before checking clients under the laws. |
| Forward a predicate to a ranking algorithm on the same type | Require both ordering laws. An arbitrary predicate cannot supply them. |
| Let an implementation call an algorithm that calls that implementation through `pass` | Reject the cycle and show each binding along the path. |
| Change a model used by a suspended resume | Recheck the next build. Settle the old request under its original binding. |

### A cycle through a forwarded predicate

Replace only the body of `at_least` with this attempt to compare a single score.

```lisp
(body
  (use check (with (of @b7f9754b30ae451ba2cb8dcd6781cce7 u8 u8)
               (by @7dd32ca96d13460fba598f70223e55c2 @055241f7efc449a3b6d3dbd0990d1171)))
  (let row (fill u8 1 a)
    (call check (slice row 0 1) b)))
```

The direct calls go from `at_least` to `has_match` and from `has_match` to `select`. The binding puts `at_least` in the possible targets of `test`. Forwarding carries it to `keep`. The call to `keep` adds the closing edge from `select` to `at_least`. Reject before evaluating the body. The model and the provider signature are unchanged.

### Changing a running service

Let a service resume after a write with a saved list of scores. Its pure resume function calls `first_best` on those scores. The old binding prefers larger scores. A proposed release prefers smaller scores. Even if the change is authorized for future work, a pending resume with `[3, 8, 5, 8]` still selects position 1 under the pinned snapshot. Only after settlement, commit and checked transfer can a new invocation select position 0. An object cache keyed only by `first_best` and `u8` would confuse those two uses.

## Finite reference check

Use the domain `{0, 1, 2}`. Represent a total boolean model by nine truth values in row-major order. Generate all 512 tables. These are model interpretations for testing the algorithms. Binding real code still requires an independent provider check.

1. Enumerate all 121 input sequences of lengths zero through four. For each table, sequence and context, collect the positions whose table entry is true. Compare `select` with this list, `has_match` with its nonemptiness and `transform` with the list of booleans. Expect 185,856 cases per algorithm.
2. Check the law expressions over every pair and triple. Exactly 27 tables are comparable and 13 satisfy both laws. Independently construct all ordered groupings of the three values, ranking values tied within a group equally. Compare the actual sets of lawful tables.
3. For each lawful table and sequence, scan for the first element that ranks at least as high as **every** element. Use `none` on empty input. Compare the fold with this oracle on all 1,573 cases. For each, try `none` and `some` of 0 through 4 and the largest `u32`. The guarantee must be defined on all 11,011 proposed results and accept exactly the oracle answers.

These finite checks exercise substitution, laws, ties and invalid results. They leave the general proofs and native cost checks to the checker and target backend.
