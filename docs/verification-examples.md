# Apace 0 · Verification cases

These fixtures exercise the [verification and evidence model](verification.md). The evidence forms use temporary handles from one checker response. The source examples remain ordinary Apace files.

## Proving a byte addition

In [`advance`](graph-examples.md#planning-a-write), the checker needs to establish that `(add sent count)` fits in a byte. It first uses `sent ≤ size` and the byte bounds to justify `(sub size sent)`. Reaching the addition means the test `count > size − sent` was false.

Suppose automatic search stopped here. Send the agent this part of the remaining work. `helper` denotes the original definition in `s0`. The path starts at its body's result expression.

```lisp
(claim add_safe
  (snapshot s0)
  (target helper body)
  (path else value)
  (status unknown)
  (reason search_limit)
  (fact fits (le (sum sent count) size))
  (fact size_limit (le size 255))
  (goal (le (sum sent count) 255)))
```

The agent returns the [linear proof](verification.md#what-an-agent-exchanges). The checker obtains both facts from the branch and types in the source. In normalized form the proof adds these rows with weight one each.

```text
fits          sent + count − size       ≤ 0
size_limit                 + size − 255 ≤ 0
goal          sent + count        − 255 ≤ 0
```

This establishes the upper bound. The operand types give the lower bound. Checking the result against the postcondition remains a separate step.

| Submitted evidence | Expected result of replay |
|---|---|
| `(linear (1 fits) (1 size_limit))` | Establish this goal. |
| `(linear (1 fits))` | Discard. The size term remains. |
| `(linear (1 fits) (-1 size_limit))` | Discard. A negative weight can reverse an inequality. |
| Same proof for a limit of 254 | Discard. The conclusion is too weak. Input `255, 255, 0` refutes that stronger bound. |
| Same proof after moving the addition before the guard | Discard. The branch fact is unavailable. Replaying `255, 255, 1` at the new site establishes overflow. |

If a producer claims the answer was checked yesterday, require the same replay or a valid local cache entry. Copying the words `status established` into the response has no effect.

## A counterexample to the wrong claim

Start from `s0`. Allow private edits to `advance` and protect `plan_write`. Replace only the helper's `ensure` with the [weaker guarantee](change-examples.md#a-guarantee-can-disappear-without-changing-any-result) that permits `none` even when the write fits.

On `6, 3, 3`, a proof using only that guarantee must consider the helper returning `none`. This would violate the caller's promise. The agent submits the following proposed failure.

```lisp
(evidence 0
  (for caller_correct)
  (counterexample (input 6 3 3) (returned none)))
```

Replay the call from the candidate. The helper returns `some(6)`. Discard the report. If reasoning from the weaker contract was the only method attempted, `caller_correct` remains `unknown`.

The checker can now prove a local lemma from the helper body. For any admitted input that fits, the guard is false and the helper returns the exact sum. The caller already establishes that the write fits on the call path. Combine these facts to establish the caller's promise. Record the lemma's dependency on the helper body. The public contract still determines one result, so actual public results agree with `s0` everywhere.

Two further edits distinguish the checks.

1. Keep the weak helper guarantee and give the helper `(body none)`. Invalidate the lemma. The helper meets its own contract, yet the same input now refutes `caller_correct`. The task fails.
2. Starting again from `s0`, weaken only the **public** guarantee. The same input and the proposed value `none` now refute equality of allowed results. Both implementations still return `some(6)`. A witness for this claim supplies a value to the two predicates, without claiming either implementation returned it.

## Quantifiers decide what counts as evidence

Consider a function with one byte input, `(require true)`, output `u8` and `(body 0)`. Give it this postcondition.

```lisp
(ensure (or (eq result 0) (gt (add result 1) 0)))
```

All 256 actual calls satisfy the first disjunct. Evaluating the predicate with input 0 and hypothetical result 255 reaches an overflow. That pair refutes the required totality of the postcondition. Similarly, one admitted input proves the domain is nonempty. Proving it empty requires ruling out every typed input.

For the [allocator](memory-examples.md#two-live-allocations), try marking the first range before checking that the second allocation fits. Return all owners correctly. With the example storage and requests 3 and 6, the first byte changes from 10 to 17 on failure. Ownership checks can pass while this witness refutes preservation of the bytes. Using one owner in both [parallel calls](concurrency-examples.md#parallel-allocation-work) fails the structural rule even without an executable witness.

## Proving a fold

[`valid_id_digits`](graph-examples.md#reading-apaces-own-ids) accepts an array of 32 bytes. There are `256^32` possible inputs. Supply an invariant over the loop cursor `i` and the accumulator `valid`.

```text
0 ≤ i ≤ 32
valid ⇔ every byte at an index j with 0 ≤ j < i is a valid digit
```

1. At entry the prefix is empty and the accumulator is true.
2. For `i < 32`, decompose the next prefix into the old prefix and byte `i`. The byte predicate is defined on all 256 values. For each of the two possible prefix truth values and each byte, check that the step computes the conjunction required by the longer prefix.
3. The cursor advances by one. At `i = 32` the invariant is the postcondition. There is no early exit.

The 512 local cases cover the step because its result depends only on that boolean and that byte. The initialization, decomposition and exit arguments extend the result to whole arrays. Trying 512 complete files gives no such coverage.

As a negative test, change only the body to accept byte 103. The step fails at `true, 103`. To establish a program failure, construct a reachable input with 31 copies of byte 48 followed by 103. The changed body returns true and the contract requires false.

## From one turn to completion

For [`flush_reply`](effect-examples.md#sending-a-partial-reply), fixing the line leaves 21 positive progress counts across six cursors, 18 zero-progress answers and one silent case. Check each exact offered suffix before supplying a reply. A list with the last answer repeated in place of the silent case still has 40 entries. Reject its coverage.

To cover every line, show that the request takes the original bytes at indices `sent` through 5 in order. The cursor test, reply bounds and update depend only on cursor and reply. A fixed test line alone could hide a replacement of a byte with a constant. A pending operation has no answer to enumerate.

Now consider one claimed line in the [writer service](concurrency-examples.md#a-writer-with-two-inbox-places). While unfinished, its cursor records the exact accepted prefix. A positive answer extends the prefix by at most the remaining length. A blocked reply preserves it. A terminal failure retains the cursor. Completing the last byte removes this item and resets the cursor for the next one.

For **successful delivery**, suppose workers dispatch fairly, the instance stays active, each operation settles and readiness eventually returns after a block. Assume the stream stays open and authorized, and that repeated offers of a nonempty suffix eventually receive a positive answer. These are deployment assumptions.

While the same item remains at the head, use the number of unaccepted bytes `6 − sent` as its rank. A blocked answer leaves it unchanged. Each positive answer strictly decreases it. When the rank reaches zero, commit removes the item. The cursor reset belongs to the next item. Successful delivery therefore takes at most six positive writes. There is no bound here on retries or elapsed time.

Drop the assumption of eventual positive progress. A stream can signal readiness and return `blocked` forever. This refutes unconditional success even with fair dispatch. Keep the prefix safety result. If the task requires unconditional delivery, a conditional proof cannot discharge it.

For the [two full inboxes](concurrency-examples.md#fairness-without-progress), establish a reachable start and replay the four dispatches. Verify the same ready order, heads, states, capacities, outstanding work and relevant environment after the fourth dispatch. If operation IDs are fresh, justify their renaming by showing no live reference or future transition can distinguish the histories. Check that repeating the cycle satisfies all fairness assumptions and leaves the same delivery unfinished. Without those checks, four dispatches show only a delay.

## Reuse and replay cases

Run each case from an empty cache and again with the indicated prior work. Supply the same evidence and sufficient checking budget. Require identical semantic verdicts.

| Prior work and change | Expected behavior |
|---|---|
| Checked [A or B](graph-examples.md#two-edits-against-the-same-snapshot) alone, then apply the other | Recheck the call. `6, 3, 4` refutes the combined candidate in either order. |
| Checked caller using only the helper contract, then edit the helper body | Reuse that conditional reasoning. Check the replacement body and any claims that inspected it. |
| Cached an empty set of callers, then add one | Refresh the query and check the new call. |
| Rename an unrelated private label | Retain the arithmetic proof. Bind the overall decision to the new snapshots. |
| Omit a required claim from the supplied bundle | Reconstruct the obligation. Establish it independently or leave it unresolved. |
| Supply a valid proof for a task that dropped the protected export | Discard it as evidence for the issued task. Check the original protection. |
| Submit two lemmas that depend only on each other | Discard the cycle. Neither supplies a premise for the other. |
| Stop enumeration partway through, then increase the budget | Resume from checked ranges or start over. Require coverage of every remaining range. |
| Reuse a source proof after changing the native target | Keep target-independent claims. Require new target evidence for release. |
