# Apace 0 · Recursion cases

These three independent source files exercise [recursion and termination](recursion.md) in the general language. Proof hints are separate checker requests. The [bootstrap profile](bootstrap-profile.md) continues to reject recursive input.

## The first position at or above a key

On sorted bytes, return the number of elements strictly below the key. This is also the insertion position before any equal elements. An answer equal to the input length is valid.

```lisp
(apace 0)

(fn @1fec5fb912314505b4addf71ce3b953a
  (label lower_bound)
  (export lower_bound)
  (contract
    (in (xs (slice u8)) (key u8))
    (out u32)
    (require
      (all (i (range (len xs)))
        (or (eq i 0) (le (at xs (sub i 1)) (at xs i)))))
    (ensure
      (and (le result (len xs))
        (all (i (range (len xs)))
          (if (gt result i)
            (gt key (at xs i))
            (ge (at xs i) key))))))
  (body
    (use search @1fec5fb912314505b4addf71ce3b953a)
    (if (eq (len xs) 0)
      0
      (let mid (div (len xs) 2)
        (if (ge (at xs mid) key)
          (recur search (slice xs (u32 0) mid) key)
          (let start (add mid 1)
            (add start
              (recur search (slice xs start (sub (len xs) start)) key))))))))
```

### Why it terminates

Take the entry length `n` as the rank. The empty case returns before any read. Otherwise `mid = floor(n / 2)` is less than `n`. The left prefix has length `mid`. On the right, `1 ≤ start ≤ n`, so the suffix length `n − start` is also strictly smaller. Both arguments remain sorted. The requirement at index zero skips the subtraction by short-circuiting.

In the left branch, sortedness puts the pivot and its entire suffix at or above the key. The smaller call establishes the partition of the prefix. If it returns the prefix length, the pivot itself is the answer. In the right branch, every position before `start` is below the key. The recursive answer is at most `n − start`, so adding `start` fits in `u32`. The guarantee defines the partition even on hypothetical results. It never indexes the input using `result`.

| Input | Key | Lengths visited | Answer |
|---|---:|---|---|
| `[]` | 7 | 0 | 0 |
| `[7]` | 7 | 1, 0 | 0 |
| `[7]` | 8 | 1, 0 | 1 |
| `[2, 7, 7, 7, 9]` | 7 | 5, 2, 1, 0 | 1 |
| `[2, 7, 7, 7, 9]` | 10 | 5, 2, 0 | 5 |
| `[7, 2]` | 7 | No body execution | `outside_domain` |

Each child length is at most `floor(n / 2)`. Even at the largest `u32` length there are at most **33 active search calls**, including the empty call. At 64 bytes per frame, a plan retaining all frames needs at most 2,112 bytes for those frames alone. Count any other live storage separately. The search reads one pivot per nonempty call. Diagnostic checks of the sorted input and returned partition also scan sequences. A bound on comparisons in the body cannot stand in for end-to-end cost.

### A reproducible failure

Change only `start` to `mid`. On `[7]` and key 8 the right call receives exactly `[7]` and 8 again. The branch is reachable, the caller cannot return until the child does, and the complete pure invocation repeats. This refutes termination. In contrast, using the key as a proposed rank for the original program merely fails to establish descent. Restore the length argument without editing source.

## Searching a finite tree

The formula searches from the left. The function searches from the right. Both should answer whether any leaf equals the key. Each recursive step is justified by the [height rule](recursion.md#height-and-induction).

```lisp
(apace 0)

(type @497de9e47fb24ac687beb220edef5f91
  (label tree)
  (shape
    (params t)
    (inductive
      (variant
        (leaf (param t))
        (fork (pair (self) (self)))))))

(spec @a80182fee4574d74ae45b72e5a458134
  (label has_leaf)
  (signature
    (params t)
    (in (node (of @497de9e47fb24ac687beb220edef5f91 (param t))) (key (param t)))
    (out bool))
  (formula
    (match node
      ((leaf value) (eq value key))
      ((fork children)
        (or (reapply (of @a80182fee4574d74ae45b72e5a458134 (param t))
              (first children) key)
            (reapply (of @a80182fee4574d74ae45b72e5a458134 (param t))
              (second children) key))))))

(fn @b895612f2b5948d99b1962204f93b5cc
  (label contains)
  (export contains)
  (contract
    (params t)
    (in (node (of @497de9e47fb24ac687beb220edef5f91 (param t))) (key (param t)))
    (out bool)
    (require true)
    (ensure
      (eq result (apply (of @a80182fee4574d74ae45b72e5a458134 (param t)) node key))))
  (body
    (use visit (of @b895612f2b5948d99b1962204f93b5cc (param t)))
    (match node
      ((leaf value) (eq key value))
      ((fork children)
        (if (recur visit (second children) key)
          true
          (recur visit (first children) key))))))
```

Check the formula first for arbitrary ordinary `t`, node and key. A leaf compares values of the same type. Each projection of `children` has smaller height than the fork. The second call is needed only when the first returns false. The formula is therefore total. Apply the same measure separately to the function.

On a leaf the result follows by symmetry of equality. On a fork the induction hypothesis identifies the result for the right child. If it is true, the parent's formula is true regardless of the left answer. Otherwise the result is the left child's answer. Totality of both child formulas justifies the reversed order. The proof needs no assumption about how many values `t` has.

### Sharing and cost

Let `a` be a leaf containing false. Make a fork with children `a, a`. Then repeat, each time using the previous value as both children. With one distinct node per level, height `h` uses `h` stored nodes plus their references. A search for true visits both children of every fork. Counting only calls to `contains` in its body traversal gives

```text
visits(1) = 1
visits(h + 1) = 1 + 2 × visits(h)
visits(h) = 2^h − 1
```

At height 20 this gives 20 distinct nodes, 20 simultaneously active function calls and 1,048,575 function invocations. The rank proves termination. It cannot justify a work budget of 20. Include the repeated formula checks separately in a diagnostic build.

A shared child already validated at one position is legal at the other. An input with a child pointing back to an ancestor is invalid. Reject it before invoking the function. Validate a reused child at the expected concrete type. A small visible node can also retain a large immutable payload.

## Two functions and one descent argument

The extra delegation here is intentional. A single number fails to decrease on the edge from `odd` to `even`.

```lisp
(apace 0)

(fn @dc2d4b3aa82a4b24a2ddc25632034e1b
  (label even)
  (export even)
  (contract
    (in (n u8))
    (out bool)
    (require true)
    (ensure (eq result (eq (rem n 2) 0))))
  (body
    (use odd_step @fc8cc4135efd4e0489117d3724fd5aa2)
    (if (eq n 0)
      true
      (recur odd_step (sub n 1)))))

(fn @fc8cc4135efd4e0489117d3724fd5aa2
  (label odd)
  (export odd)
  (contract
    (in (n u8))
    (out bool)
    (require true)
    (ensure (eq result (eq (rem n 2) 1))))
  (body
    (use even_step @dc2d4b3aa82a4b24a2ddc25632034e1b)
    (not (recur even_step n))))
```

A checker can infer the phase order. An agent can also suggest it in a focus where `parity` names the group and `even` and `odd` name its members.

```lisp
(hint 0 (for parity)
  (decreases
    (even n 0)
    (odd n 1)))
```

Compare the two coordinates from left to right. The call from `odd(n)` changes `(n, 1)` to `(n, 0)`. For positive `n` the call from `even(n)` changes `(n, 0)` to `(n − 1, 1)`. The second coordinate may increase because the first decreased. At zero `even` makes no call. The remainder switches between zero and one on consecutive bytes, proving both guarantees by the same induction.

For depth, `2 × n + phase` is an equivalent natural rank in this example. Use exact arithmetic for that expression. A byte multiplication would overflow. The longest chain is `odd(255)` with 512 active calls. Neither function alone supplies the whole proof.

## Other decisions to check

| Edit or input | Expected outcome |
|---|---|
| Spell one internal edge `call` or `apply`, even under a false guard | Reject the unmarked cycle. |
| Use `recur` on a direct helper outside the group | Reject the misplaced marker. |
| Pass `(slice (param t))` instead of `(param t)` around a group | Reject static argument growth before specialization. |
| Route a call back through a supplied comparison or a turn's resume | Reject the indirect or effectful cycle. |
| Give a recursive formula on `integer` the candidate rank `n` while recursing at `n − 1` | The expression has no lower bound over all integers. Reject the rank. Check the negative inputs too. |
| Use the result of a recursive call to establish that same call is smaller | Reject the circular evidence. |
| Carry the input vector through a private recursive call and use the moved binding afterwards | Reject the second use. A smaller rank restores no ownership. |
| Replace a `self` child with a reference to the enclosing type ID, or remove the only base arm | Reject the type declaration. |
| Run out of evaluator steps on a deep but decreasing traversal | Leave the run incomplete. Do not synthesize a return value. |
| Decrease every call but exceed the deployment's stack reservation | Keep the source termination result. Require a different lowering, tighter bound or deployment plan. |

## Finite reference checks

1. Enumerate every byte sequence of length zero through eight over `{0, 1, 254, 255}`. Exactly 495 of the 87,381 sequences are sorted. On each sorted sequence try every byte key, giving 126,720 calls. Compare with a linear count of smaller bytes. Try every result from zero through the length and the largest `u32` against the guarantee, giving 1,064,448 proposed results. Only the oracle answer should pass. On every unsorted sequence check rejection before the first pivot read.
2. At height one take the two boolean leaves. To get all trees of height at most `h + 1`, take those two leaves and every ordered pair of trees of height at most `h` under a fork. At height at most four this gives 1,446 values. Check both keys on every tree, giving 2,892 searches. Compare the function and formula with membership in an independently collected list of leaves.
3. Evaluate both parity functions at all 256 inputs. Compare with the low bit. Check the tuple strictly decreases on every edge and the measured depth, including entry, is `2 × n + 1` for `even` and `2 × n + 2` for `odd`.

Replay the unchanged files after each failed edit. A cached failure from a different body, group or proposed rank must not survive as a verdict on these programs. Sampling the tree shapes or testing all byte inputs does not discharge the generic tree proof.
