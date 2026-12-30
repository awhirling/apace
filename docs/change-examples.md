# Apace 0 · Change cases

These fixtures exercise the [change model](changes.md) against [`plan_write` and its private helper](graph-examples.md#planning-a-write). The original snapshot is `s0`. In each request `caller` denotes `plan_write` and `helper` denotes `advance`. All examples use the same three unsigned byte inputs. The public function promises to return the next offset for every write that fits, including an empty write, and `none` for an oversized request.

## One request, three independent checks

Consider a six-byte buffer with three bytes already sent. The client asks to write three more. The only result allowed by the original contract is `some(6)`.

| Candidate | Meets its own contract? | Allowed results on this input | Actual result |
|---|---|---|---|
| Original | Yes | `some(6)` | `some(6)` |
| Change only the caller's guard from `gt` to `ge` | No | `some(6)` | `none` |
| Change the guard and the promise to reject exact fits | Yes | `none` | `none` |
| Let the contract permit refusal of a valid write | Yes | `some(6)` or `none` | `some(6)` |
| Starting from that weaker contract, always refuse | Yes | `some(6)` or `none` | `none` |

For these comparisons, assume the task grants write access to the relevant parts and uses the default `exact` policy. Granting that access lets us test the semantic rules even when scope alone would have caught an edit. The [preservation cases](preservation-examples.md) compare the same changes under other rules.

### An implementation and contract can agree on the wrong answer

To construct the version that rejects exact fits, change the caller's guard to `(ge count (sub size sent))`. In its postcondition change `(le (sum sent count) size)` to `(gt size (sum sent count))`. Keep the helper unchanged. The checker should return this diagnostic.

```text
rejected    plan_write    preserve
input       size 6    sent 3    count 3
domain      admitted in both
allowed     some(6) → none
returned    some(6) → none
reason      an exact fit must still succeed
```

### A guarantee can disappear without changing any result

Starting again from `s0`, leave both implementations untouched and replace only the caller's postcondition.

```lisp
(ensure
  (or (eq result none)
      (eq result
        (if (le (sum sent count) size)
          (some (add sent count))
          none))))
```

The checker should return the **newly permitted result** as the witness. Running the candidate still returns `some(6)`. A comparison confined to observed outputs misses the lost guarantee. A compact agent response could look like this, with `draft` bound to the candidate snapshot.

```lisp
(decision rejected
  (compare s0 draft)
  (target caller)
  (rule preserve)
  (finding added_permitted_result
    (input 6 3 3)
    (value none)
    (returned_before (some 6))
    (returned_after (some 6))))
```

Now treat that weaker version as a hypothetical accepted baseline. Replace the caller's entire body with `(body none)`. The contract is identical on both sides. `exact` catches the regression. `contract` permits it. An `observable` rule protecting the distinction between `some` and `none` catches it as well.

### A precondition can remove a promise

From `s0`, replace only the **public** precondition with `(and (le sent size) (le count (sub size sent)))`. The old caller handled `6, 3, 4` by returning `none`. The new caller makes no promise about that input. Report a lost input without executing the candidate outside its domain.

[Edit B](graph-examples.md#two-edits-against-the-same-snapshot) applies this restriction to the **private** helper within the `simplify_planning` task. Its original caller already checks the length. B alone preserves the public boundary and needs no additional approval. Adding `(preserve helper)` to the task makes B fail on `6, 3, 4`.

## Authorizing an exact-fit repair

Suppose a project already shipped the version that rejects exact fits as snapshot `s1`. The developer asks for one change.

> Make `plan_write` accept exact fits, including empty writes at the end of a full buffer.

The issuer translates this into one task. The forms here show the checkable rules. The task record retains the request and applicable project policy alongside them.

```lisp
(task repair_exact_fit
  (base s1)
  (mode develop)
  (write caller contract body)
  (preserve exports)
  (replace caller
    (when (eq (sum sent count) size))
    (expect (some size))))
```

The task selects exactly the inputs whose mathematical sum equals the size. On all other inputs the original rules of `s1` still apply. The agent can submit the following replacement under that task.

```lisp
(change s1
  (set caller
    (contract
      (in (size u8) (sent u8) (count u8))
      (out (option u8))
      (require (le sent size))
      (ensure (eq result
        (if (le (sum sent count) size)
          (some (add sent count))
          none)))))
  (set caller
    (body
      (use step helper)
      (call step size sent count))))
```

The helper already handles exact fits. Expect `accepted` with zero further questions. A partial fix that leaves `6, 6, 0` returning `none` fails. So does a proposal allowing either answer on exact fits. Return the witness to the agent for repair. The original instruction still covers the retry.

## Extending the domain

An alternative request starts at `s0`.

> Handle invalid cursors.

Suppose there is no project rule for a cursor beyond the end. An agent could refuse every such write or move the cursor back to the end before planning. These differ even for an empty write. Resolve the choice once before issuing the task.

> On a six-byte buffer with the cursor at seven, should we reject every write, or move the cursor back to six and allow empty writes?

The developer chooses rejection. The same task follows directly from “Return `none` whenever the cursor exceeds the buffer size,” with no clarification.

```lisp
(task handle_invalid_cursor
  (base s0)
  (mode develop)
  (write caller contract body)
  (preserve exports)
  (extend caller
    (when (gt sent size))
    (expect none)))
```

Replace the public precondition with `true`, leave its postcondition intact and use this body.

```lisp
(body
  (use step helper)
  (if (gt sent size)
    none
    (call step size sent count)))
```

The new branch must run before invoking the helper. At `6, 7, 0` the helper's precondition would fail. At `6, 6, 0` the caller must still return `some(6)`. Expect `accepted` without another question. Leaving the original precondition intact fails the required extension.

## Interaction cases

Count human interactions after the original request. Assume the project delegates routine task preparation and reserves Strict reviews for a person. Each row starts independently.

| Request or event | Expected result | Extra rounds |
|---|---|---|
| Try the exact-fit repair in Vibe | Keep a draft. The head stays at `s1` even if all checks pass. | 0 |
| Develop the repair, including a failed attempt on empty writes | `rejected` with a witness, then `accepted` on retry. | 0 |
| Maintain `plan_write` under “simplify write planning” at `s1` | Preserve refusals on exact fits. Reject an unsolicited repair. | 0 |
| Maintain with the explicit exact-fit instruction above | Accept the verified repair. | 0 |
| Strict with the same instruction and no prior contract review | `review` for the protected contract, then `accepted` after approval and revalidation. | 1 |
| Strict with a revised body under the same reviewed contract and assumptions | Recheck the implementation and reuse the decision. | 0 |
| Develop invalid cursor handling with no specified outcome | Clarify once, then accept the verified extension. | 1 |
| Develop the explicit `none` rule | Accept the verified extension. | 0 |
| Simplify 30 functions including 12 private contract edits in one authorized area | Validate the entire proposal and all affected callers. Accept if protected behavior is preserved. | 0 |
| Strict with an unresolved proof and an unreviewed protected contract | Return `unknown`. The agent can try another proof or implementation. | 0 |

### One decision across several edits

For a batching test, request both the repair and the explicit cursor extension at `s1` in Strict mode. Exact fits imply `sent ≤ size`, so the selected inputs are disjoint. Review the resulting public contract once with both effects visible. If the agent later proposes allowing refusals on exact fits, reject that proposal against the issued task. The existing review cannot authorize the change.

Now suppose a second export, `preview_write`, also rejects exact fits. The request says “Allow exact fits throughout write planning.” The project lists both exports as write planning operations. The first draft of the task covers only `plan_write`.

- In Develop, the agent can propose the missing `replace` case and corresponding write scope. A delegated reviewer can match both to the original request and project list, issue the amended task and let the agent proceed without interrupting the user. Verify each export independently.
- In Maintain, the request leaves the individual exports unnamed. Ask once whether it covers both `plan_write` and `preview_write`. Until authorized, preserve both exports and keep the incomplete feature in draft.
- In Strict, present both protected contract changes in one review. If approved independently, changing one contract leaves the other decision valid while its assumptions hold. If the reviewer required both contracts to change together, neither approval applies in isolation.

## Finite reference results

Enumerate all triples of bytes. Compare domains before invoking a function. On each admitted input, determine the allowed results independently of the returned value. For the clauses above an equality gives a singleton set, and the weakened clause adds `none`. Check that the returned value belongs to the set. Never count an invalid internal call as an ordinary refusal.

| Comparison | Expected observation |
|---|---|
| `s0` against `s1` | 32,896 of 8,421,376 admitted inputs change both guarantee and result. Of those, 256 are empty writes. |
| `s0` against the weaker contract | 2,829,056 inputs newly permit `none`. No actual output changes. |
| Weaker contract against always refusing | 2,829,056 outputs change. No guarantee changes. |
| `s0` against a stricter public precondition | 5,592,320 inputs lose coverage. All common results agree. |
| `s1` against the requested repair | All 32,896 selected inputs are repaired. No other result changes. |
| `s0` against the extension | 8,355,840 inputs gain coverage. All previously admitted inputs keep their guarantees and results. |

## Acceptance under concurrent edits

| Situation | Required decision |
|---|---|
| A and B both start at `s0` | Accept either alone without interrupting the user. Reject the second in either order. At `6, 3, 4` the combined caller would violate the helper's precondition. |
| An unrelated label changes during review | Rebuild against the new head. Reuse unaffected evidence and review when their inputs still match. Keep the label change. |
| A new caller appears while B waits | Include it in validation. If it can call the stricter helper with an excessive count, reject B. |
| A Strict proposal rewrites the reviewed protected contract to an equivalent form | Recheck the transition. The exact contract differs, so request review of that difference if otherwise valid. |
| The project makes the helper read-only while B is pending | Refresh the task and reject the out-of-scope writes. The old grant cannot override the new rule. |
| The repair's starting behavior changes while the task is open | If a write target diverged or the approved starting case no longer holds, return `conflict`. If the whole edit already landed, return `unchanged`. |
| In a private copy of the weaker example, a task protects the caller and requests guaranteed success on exact fits. Another task changes only its helper to refuse those writes. | The private caller's contract and body are untouched, but its result on `6, 3, 3` changed. Return `conflict` for the stale `replace` task. |
| Two cases select the same input, or a case selects no inputs | Reject the task. For example, exact fits and empty writes overlap at `6, 6, 0`. |
| The checker exhausts its budget after finding no mismatch | Return `unknown` unless another sufficient check establishes the required claim. |

## An accepted change can still be unsafe to activate

In a future streaming service, request 41 has already added 5 to a total of 7. The socket accepted `41=` from the reply `41=12\n`. Request 42, adding 2, was accepted under the old rules and is waiting. The new release doubles additions for newly accepted requests.

After handover, the next bytes must be `12\n42=14\n`. If request 43 then adds 2, its reply is `43=18\n`. Both the original operation and the old interpretation of queued work survive removal of the old code. An upgrade can carry the already resolved delta for 42, or wait for that work to finish.

Refuse the switch if the last write completion is unresolved, two versions could write to the socket, or the new state cannot represent the old obligation. Before the switch the original owner can resume. After a new external action, restoring the old snapshot alone cannot undo it. This example assumes a working connection and no crash. The [effect cases](effect-examples.md#replacing-the-service) trace the handover using explicit requests and completions.
