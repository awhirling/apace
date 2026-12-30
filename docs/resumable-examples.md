# Apace 0 · Resumable computation cases

Design fixtures for [resumable computations](resumable.md). The two source blocks are independent `(apace 0)` files for the general language. Driver traces use logical positions for inspection. Application code cannot read a checkpoint's private fields.

## Following links to a fixed point

Each entry in a four-byte table points to an entry in the same table. Follow the links until the current entry points to itself. An agent implementing a compiler pass has a similar choice when repeatedly simplifying a term. A stable term can be returned. Alternation between two terms must never be mistaken for stability.

```lisp
(apace 0)

(fn @7c8a6103eb684c2794f8f3c699fc946b
  (label settle)
  (export settle)
  (contract
    (in (links (array u8 4)) (start u8))
    (out u8)
    (resumable)
    (require
      (and (gt 4 start)
        (all (v links) (gt 4 v))))
    (ensure
      (and (gt 4 result)
        (eq (at links result) result))))
  (body
    (iterate (pos start)
      (let successor (at links pos)
        (if (eq successor pos)
          (stop pos)
          (next successor))))))

(fn @9b7c7397c5ab4d70b98572442169648c
  (label try_settle)
  (export try_settle)
  (contract
    (in (links (array u8 4)) (start u8) (allowance u32))
    (out (option u8))
    (require
      (and (gt 4 start)
        (all (v links) (gt 4 v))))
    (ensure
      (match result
        (none true)
        ((some i)
          (and (gt 4 i) (eq (at links i) i))))))
  (body
    (use seek @7c8a6103eb684c2794f8f3c699fc946b)
    (within seek allowance links start)))
```

The invariant is just `pos < 4`. The starting requirement establishes it. One step reads a valid entry and the requirement on every table element establishes the next position's bound. On a stop the guard establishes that the position points to itself. The first conjunct of each guarantee guards the hypothetical read even if the proposed result is 255.

The function promises a fixed point **if it returns**. It says nothing about every table having one, nor does it promise to find a fixed point in an unrelated part of the table. A caller relying on the particular path needs the actual computation or stronger evidence. `try_settle` also permits `none`. Its implementation returns `none` exactly when the specified prefix has no stop.

### Pausing just before an answer

Use `links = [1, 2, 3, 3]` and `start = 0`. Pass the latest ready revision to each request.

| Request | Positions examined in this request | Observation | Total steps |
|---|---|---|---:|
| Start | None | Ready at 0 | 0 |
| Advance by 2 | 0, 1 | Paused at 2 | 2 |
| Advance by 0 | None | Paused at 2 | 2 |
| Advance by 1 | 2 | Paused at 3 | 3 |
| Advance by 1 | 3 | Finished with 3 | 4 |

The third step **reaches** position three. The fourth **tests** it. With one grant of ten the run still ends on step four. `try_settle` with allowance three returns `none`. A new call with allowance one examines position zero again. Continuing the original job with one step finishes it.

With `links = [1, 0, 2, 3]` and the same start, two steps restore position zero with exactly the original inputs. This proves the computation will keep cycling. An allowance of zero, four or a million cannot turn it into a negative answer about the whole table. Starting at two in the same table finishes on the first step.

### A progress claim for selected inputs

Suppose a task requires a result on tables whose links never decrease. The following task clause uses `settle` as a [focus handle](graph.md#what-an-agent-receives). The issuer fixes the domain and bound. The implementation agent supplies the proof.

```lisp
(progress settle
  (when (all (i (range 4)) (ge (at links i) i)))
  (within_steps (difference 4 start)))
```

Intersect `when` with the admitted input domain. The condition is defined on every typed input and the identity table witnesses feasibility. The exact expression `4 − pos` is positive at every active state. On a next, the link is at least the current position and differs from it. It must increase, decreasing the bound by at least one. At position three a stop is mandatory. This establishes the promised bound, including the final test. The trace above refutes `3 − start`. Dropping `when` makes the claim false on the two-cycle.

For the tighter proposed limit, return the smallest relevant failure to the agent. The trace lists active positions from initialization through the last allowed transfer.

```lisp
(finding settle
  (claim (within_steps (difference 3 start)))
  (verdict refuted)
  (input (links 1 2 3 3) (start 0))
  (positions 0 1 2 3)
  (after 3 paused))
```

Three steps without a stop disprove this bound. They leave eventual completion open until a separate argument or the fourth step establishes it. If only an attempted rank failed, report the unproved decrease instead of this finding.

### Finite replay

Enumerate all `4⁴` tables over `{0, 1, 2, 3}` and all four legal starts. As an independent oracle, record distinct visited positions until a position repeats. A cycle of length one gives a stop on the last distinct visit. A longer cycle means no stop.

| Step of first stop | Inputs | Eventual cycle length without a stop | Inputs |
|---:|---:|---:|---:|
| 1 | 256 | 2 | 312 |
| 2 | 192 | 3 | 120 |
| 3 | 96 | 4 | 24 |
| 4 | 24 | — | — |
| **Total** | **568** | **Total** | **456** |

For every input try each allowance from zero through eight. Compare the result, current position and number of steps with the oracle. Compare the bounded wrapper on all 9,216 cases. For each allowance try every split into two nonnegative parts, including zero. Expect 46,080 comparisons. If the first grant finishes, never advance it again. Also evaluate the guarantee at every possible result byte for each admitted input, covering 262,144 pairs.

Of the 1,024 inputs, 96 satisfy the progress selection. All must finish within the claimed bound and 41 attain it. For the first trace with grants 2, 0, 1 and 1, count one body entry, four outer iterations and four body reads. The requirement visits the four links once, and the guarantee reads the fixed entry once. Rechecking the requirement on every advance would give a different diagnostic count.

Try an invalid link in an otherwise unused position and an out-of-range start independently. Each fails entry even at zero allowance. A draft with an invalid read in its **step** must pause at zero and fault when the bad operation is first executed. Neither observation excuses the invalid source from the universal checks.

### An optimization that changes a caller

Suppose the candidate tests the successor too, stopping immediately when that successor points to itself. It finds the same eventual answer on every table. For the first trace it now finishes on step three. A caller asking for three steps sees `some 3` in place of `none`. Across the finite replay this changes the first stop on 312 inputs.

That difference refutes [exact preservation](resumable.md#preserving-a-computation). A backend can still combine iterations when it respects every requested cutoff and cancellation boundary. The agent can also improve table access or prove a check redundant without changing the logical step.

## Searching without an upper bound

Look for the first natural number satisfying a statically [bound predicate](behavior.md#what-a-provider-promises). Use unary natural numbers to make the storage obligations visible. Each is a finite [inductive value](recursion.md#finite-recursive-values). There is no largest candidate and no wrapping increment.

```lisp
(apace 0)

(type @6e2eda8cc5634221b2f7a0580fb5d655
  (label natural)
  (shape (inductive (variant (zero) (succ (self))))))

(spec @7ef348f2535e4e2984ed5b5c9c9c4ec0
  (label missed_before)
  (signature
    (models (accepts (in @6e2eda8cc5634221b2f7a0580fb5d655) (out bool)))
    (in (n @6e2eda8cc5634221b2f7a0580fb5d655))
    (out bool))
  (formula
    (match n
      (zero true)
      ((succ prev)
        (and (not (apply (model accepts) prev))
          (reapply (with @7ef348f2535e4e2984ed5b5c9c9c4ec0 (model accepts))
            prev))))))

(fn @e04f4bc1387f4cceb92f16a21a225822
  (label first_hit)
  (export first_hit)
  (contract
    (behaviors (accepts (in @6e2eda8cc5634221b2f7a0580fb5d655) (out bool)))
    (in)
    (out @6e2eda8cc5634221b2f7a0580fb5d655)
    (resumable)
    (require true)
    (ensure
      (and (apply (model accepts) result)
        (apply (with @7ef348f2535e4e2984ed5b5c9c9c4ec0 (model accepts)) result))))
  (body
    (iterate (n (tag @6e2eda8cc5634221b2f7a0580fb5d655 zero))
      (if (call accepts n)
        (stop n)
        (next (tag @6e2eda8cc5634221b2f7a0580fb5d655 succ n))))))
```

`missed_before(n)` says that every smaller candidate failed. It terminates by descent to `prev`. It is the invariant of the execution loop. At zero it is true. On a failed test, the provider agreement gives a false model answer for the current candidate. That fact and the invariant prove `missed_before(succ n)`. A successful test establishes both parts of the guarantee. The algorithm moves upward while the formula used to check it recurses downward.

Check these bindings with pure providers agreeing with the named models. In the table, number `k` denotes `k` successors of zero.

| Predicate | Grants | Expected observations |
|---|---|---|
| Always true | 0, 1 | Pause at zero, then finish with zero. |
| True exactly at 4 and 6 | 2, 2, 3 | Pause at 2, pause at 4, then finish with 4 using one more step. |
| Always false | 8, 8 | Pause at 8, then at 16. No legal final answer. |

For any satisfying witness `w`, the checked search stops in at most `height(w)` steps. Either an earlier test wins or the search reaches and tests `w`. This progress argument uses the particular binding. It cannot establish unconditional completion for an unknown predicate.

For a finite replay, model every subset of the first eight candidates as the accepted set, with false on all larger candidates. For each of the 256 models try all ordered pairs of grants from zero through eight. Compare 20,736 split runs with a single grant of the sum and an independent least-member lookup. After eight steps 255 models have produced a result. The empty set leaves the computation at eight. An independent proof that the empty predicate is always false establishes divergence. No finite prefix alone proves that property for an arbitrary predicate.

### Storage and cancellation

In a test representation a candidate of value `n` retains `n + 1` nodes. A failed test allocates one new node pointing at the old candidate. The predicate uses no extra nodes in this pool. With nine nodes reserved, initialization and eight unsuccessful steps fit exactly. At the pause all nine nodes remain reachable.

A driver admitting just that prefix can decline a further grant until it obtains more capacity. The checkpoint still denotes eight. A deployment promising unlimited further steps on the always-false binding cannot use this representation with that fixed reservation. A constant-size counter that wraps at 255 changes the source computation. Price the predicate, diagnostic checks, frame storage and cancellation cleanup separately.

Run these driver tests with the four-entry table or the unary search, assuming the selected storage fits.

| Event | Expected decision |
|---|---|
| Two workers claim the same ready revision | At most one succeeds. A zero-step pause also invalidates its input revision. |
| Cancel before the next step is claimed | Retire the job without another step. Release its retention exactly once. |
| Cancel during a step that chooses `next` | Finish that step, discard the successor and report cancellation. |
| Cancel during a step that chooses `stop` | Publish the checked result. Cancellation is too late. |
| Change the predicate while the old job is paused | The old job still uses its original implementation and model. |
| Replace a provider with one that accepts an earlier missed value | Reject a transfer carrying that missed prefix without a valid relation. The old job may continue. |
| Retain a borrowed view or a vector in the state | Reject the state type. A frozen slice is legitimate if its backing survives. |
| Bind a predicate that calls back into the search via `within` | Reject the resulting cycle even with a literal allowance of zero. |
| Give the evaluator too little time to finish a step | Report an unfinished evaluation. Do not fabricate a completed step or a pause. |

For a concrete upgrade test, pause at three with a predicate accepting only four. A replacement accepting only one invalidates `missed_before(3)`. Starting from zero under the replacement would have finished on step two. Reject the transfer. Two more steps under the original binding must still return four.

For each table and start, claim a revision, attempt a concurrent claim and pause with zero steps. Retry the stale revision. With the new revision test cancellation before the first step, during it and after its transfer, on separate runs. Across the 3,072 runs verify that no stale claim succeeds, each job releases its retention exactly once and a completed stop always wins against a later cancellation.
