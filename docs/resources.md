# Apace 0 · Resource accounting

Design draft for [verification](verification.md) and [execution environments](environments.md). The [worked cases](resource-examples.md) follow a search, a growing vector and a service sending a reply.

**State the limit at the boundary that needs it. Derive the costs inside that boundary.** An agent should be able to change a helper, recover a lost bound and check the result without asking for a decision on every allocation or call.

A search can find its answer in four pivot reads while the diagnostic build checks the entire input. A writer can release its worker and still hold a message, a stream reservation and the right to resume. A useful accounting report says exactly what was counted, where, for how long and under which assumptions.

## Who sets a limit

| Quantity | Meaning | Who controls it |
|---|---|---|
| Program limit | A value such as a vector's element limit or the largest request allowed by a slot | The program and its interface |
| Budget | A requirement such as at most 512 stack bytes for a selected entry | The issuer, project policy or deployment |
| Bound | A checked statement about what an execution can consume | The checker, using reconstructed evidence |
| Reservation | Capacity committed to accepted work for a stated lifetime | The host |
| Quota | A cumulative allowance shared by specified users of a resource | The authority granting it |
| Measurement | What a recorded run or experiment consumed | An authorized runner |

Keep budgets outside ordinary function signatures, in the [issued task](changes.md#from-request-to-task), standing policy or deployment. They are versioned inputs to the decision. A proposal can supply an implementation, cost derivation or alternative plan. It cannot replace an applicable limit, narrow its domain or declare its own price for an operation.

In the absence of an issued work limit, require no separate work proof for an ordinary helper. The selected deployment still needs a safe storage plan and any guarantees its providers require.

A pure function cannot read the remaining budget. Running out of proof search time leaves unfinished claims. A build that cannot fit does not change the answer of `push`, `post` or a recursive call. Make a user-visible limit explicit in the program or protocol if callers need to act on it.

## A checkable budget

Use an ordered record per requirement. For example, this task limits explicit element reads in the [binary search](recursion-examples.md#the-first-position-at-or-above-a-key) on sorted inputs of length at most eight.

```lisp
(budget short_search
  (subject (entry @1fec5fb912314505b4addf71ce3b953a))
  (scope invocation)
  (domain (and (le (len xs) 8)
            (all (i (range (len xs)))
              (or (eq i 0) (le (at xs (sub i 1)) (at xs i))))))
  (model source_0)
  (measure (body reads))
  (at_most (integer 4)))
```

The budget name identifies a clause within the issuing record. Resolve handles at issuance. Compare each applicable limit independently. A spare byte in one pool cannot pay for an extra operation or cover a missing byte in another pool.

| Field | Required meaning |
|---|---|
| `subject` | Entry reference, artifact, instance, route or deployment. Pin type arguments and [behavior bindings](behavior.md#graph-execution-and-builds) when concrete. A generic claim covers all legal bindings unless the issuer explicitly specializes it. |
| `scope` | Where accounting starts and ends, including the party charged. For a shared resource give the pool or authority and its reset rule. |
| `domain` | An issued predicate on entry values or a reference to a fixed admission window and service assumptions. Establish that it is feasible and that the candidate still accepts the required work. |
| `model` | Versioned counting rules. For a target include the artifact, layout, adapters, enabled checks, runtime and scheduling plan being judged. |
| `measure` | A counter, a peak, an amount retained at a named boundary or a static quantity, with its unit and any pool or slot. |
| `at_most` | An inclusive limit of specification type `integer` in that unit. It may depend on the original inputs. |

Use [specification expressions](specifications.md#expression-rules) with names bound by position. Require the domain predicate defined on every typed input and the limit defined and nonnegative throughout the selected domain. Resolve any formulas in the issued snapshot. A limit can use the original length, independent of the final length or the branch the candidate chooses. Use exact arithmetic for totals and bounds. A native monitor must represent every permitted charge or check against remaining capacity before adding. Evaluating the budget is checker work. If a host runs an admission test, include the cost of that test in its own plan.

For each selected input and each legal execution, the measured quantity must stay within the limit. Include every legal reply, schedule and starting state under the pinned assumptions. For a cumulative limit or a peak, check **all finite prefixes**, including failed, suspended and unfinished work. A retained quantity is checked at each occurrence of its named boundary. Establish reachability separately when a task requires that boundary to occur.

### Scopes

- **Invocation** covers entry through return, including descendants. Account separately for returned storage until its last observer releases it.
- **Phase** covers one [scheduler dispatch](concurrency.md#the-reference-scheduler). Include preparation and submission, or resume and commit, with the associated queue transitions. A pure completion commits in its start phase.
- **Item** follows one accepted work ID from admission through its turns, waits and terminal disposition. Transfer its history on handover. A failed item can still retain data for supervision. Carry these obligations in the instance account until discharged. If supervision resumes the same item, continue its original account. Posting creates a separate receiving item. An end-to-end budget must explicitly include downstream work.
- **Instance or deployment** covers the named participants and pools together, including admission, events between dispatches, cleanup and overlapping generations. Continuous operation needs an invariant or a specified interval. There is no implicit reset at a turn or upgrade.

Attribute every event in a deployment once to a responsible activity, including rejected admissions and duplicate notifications. Nested claims can observe the same event. Do not add an inclusive parent total to its child totals.

## Counting rules

### Source

The first portable model, `source_0`, counts specific events of the [reference evaluator](execution.md#expressions-and-order). It has three selections. `body` counts executable work throughout the call tree, `checks` counts evaluated requirements, guarantees and their formulas, and `combined` counts both. A nested call's contract stays in `checks`. The model follows the diagnostic semantics even if a native build can remove a check.

| Counter | Charge one for each |
|---|---|
| `entries` | Function body entered, including the root, or named formula entered in a check. Count a recursive entry again. |
| `iterations` | Item whose loop step or finite specification term begins. Include the item causing an early exit. A `fold` uses its loop expansion. |
| `reads` | Successful explicit `at` or `load` of one element, regardless of element size. |
| `pushes` | Evaluated `push` reaching its fit test, including a refusal. |
| `appended` | Element logically added by a successful `push` or `extend`. |
| `comparisons` | Evaluated scalar or aggregate comparison reaching its test. One aggregate `eq` is one comparison regardless of its internal traversal. |

Charge only evaluated operations. For `comparisons` count each explicit `eq`, `le`, `ge`, `gt` or `between` once. A branch on a boolean or an implicit bounds check contributes no comparison. An untaken arm costs no events. A short-circuited operand has none. `all` and `any` still visit every position according to their [definedness rules](specifications.md#guards-and-finite-collections). Count both arms of a successful `par` and all calls through concrete providers. A named formula reused in two evaluated positions contributes twice. Ignore caching by the checker.

These counters answer narrow questions. For example, a slice comparison can perform a long traversal with zero explicit `reads`. A generic algorithm can establish a bound on calls plus a term for the provider's work. Discharge the latter at the actual binding, including element equality, copying, retention and cleanup. A claim about total machine work needs a target model.

### Target and protocol

A target model assigns costs to the selected lowering. Bind the exact image and each provider's guarantees. Derive instruction or block execution counts from reachable control flow, including generated checks and slow paths. Include runtime calls, allocation, growth, copies, synchronization, dispatch, adapters, cleanup and any work deferred beyond the initiating phase. Charge a provider by its verified summary or expand it. Do not count both. Record trusted assumptions explicitly.

For a weighted work limit, the issuer pins a complete table of nonnegative integer charges and units. Multiply event counts by their charges and add in exact arithmetic. A bulk operation needs a size-dependent cost or a justified maximum. An unpriced operation leaves an incomplete work claim. Use separate measures for image bytes, per-worker stack bytes, peak live bytes per pool, retained bytes, bytes copied and occupied slots. State whether a quantity counts physical storage, a client charge or a reservation.

The `protocol_0` model follows [normalized interactions](effects.md#dispatch-and-settlement). Select a counter and a resolved slot, as in `(offered_bytes tx)`. Follow forwarded slots back to the boundary being checked. Charge the same request once across the forwarding chain.

| Counter | Charge |
|---|---|
| `requests` | One when preparation produces a valid request, even on later denial. A fault before this point costs no request. |
| `offered_bytes` | The requested write length at that same point. |
| `submissions` | One when the request actually reaches the resource. A pre-submission denial contributes zero. |
| `accepted_bytes` | Confirmed write progress at the first valid settlement, before resume. |
| `admissions` | One when a `post` appends its envelope, even if the sender has yet to resume. |

A duplicate notification can consume processing work but cannot add a second effect. For a pending write the accepted count includes only confirmed progress. Use the outstanding hold to cover what might already have happened.

Work units and dispatch counts alone give no wall-clock guarantee. Establish a deadline only under a model that bounds execution time, contention, interference, scheduling and any external waits. Keep [measured performance](verification.md#limits-of-evidence) tied to its workload and machine.

## Combining costs

Carry along the value and path facts that determine each cost. At a boundary record cumulative use, incoming and outgoing live resources, and peak occupancy by pool. Include a description of the live allocations and any outstanding duties. A single number cannot establish all of those facts.

| Construct | How to combine |
|---|---|
| Sequence or call | Add cumulative costs. Carry surviving values and reservations into the next step. Keep a live caller frame during a nested call unless reuse is proved. |
| Choice | Charge the guard and the selected path. For an upper bound take the maximum over feasible alternatives. Keep correlated choices together when a coarse sum fails. |
| Iteration | Prove an invariant over the processed prefix, including any carried storage. Cover early exits and exhaustion. Sum actual per-step bounds or use a proved uniform maximum. |
| Recursion | Use [well-founded induction](recursion.md#checking-a-group-together) to check a proposed cost recurrence for every member. Include each child actually invoked. Bound simultaneous depth separately. |
| Parallel arms | Add total work and scheduling overhead. The ideal dependency path includes the longer arm plus fork and join. For occupancy, cover every permitted overlap and the lifetime of intermediate results. |
| Service transition | Preserve the resource invariant from each legal state through every intermediate event to the successor. Include waits, failed work, completion delivery and migration. |

For one physical pool, summarize a concrete interval by signed change `d` and largest increase `p` over starting occupancy, including zero. If the first interval's exit is the second's entry, sequence composes as follows.

```text
d = d1 + d2
p = max(p1, d1 + p2)
peak bytes = initial bytes + p
```

Count distinct live backing once in this pool. Releasing a descriptor changes occupancy only if it actually frees storage. Check ownership, nonnegative occupancy and [placement](environments.md#accounting-for-memory) independently. A negative change requires a proved release before using it as credit. The formula applies to a single ordered history. A concurrent plan needs an overlap argument.

For amortized work, supply a nonnegative potential `P` on the state and prove `cost + P(after) ≤ allowance + P(before)` on every transition. Sum over a prefix and include its initial potential. This proves a cumulative bound. A separate phase maximum must still cover the most expensive transition.

## Reservations and quotas

The host checks the plan against actual capacity at [activation and admission](environments.md#when-to-reserve). For a reusable pool establish space for all simultaneously outstanding promises, including accepted but idle work. Carve allocations from reserved capacity. Avoid adding the reservation to the allocations it already covers. A free slot can be used again only after discharge or checked transfer of the prior obligation.

For a cumulative quota `Q` maintain a shared account with confirmed spending `S` and outstanding holds `H`. The invariant is `0 ≤ S + H ≤ Q` with nonnegative components. All grants drawing on the same allowance share the account. Serialize changes with the relevant authority and operation identity.

1. Before an irreversible submission, hold enough for every possible result. Convert any earlier admission hold into the operation hold without charging it twice. For a confirmed-byte quota, a write of `n` needs coverage for `n`.
2. On the first valid settlement, convert the confirmed charge to spending. Release unused coverage or restore it to an outstanding promise. A quota on submissions instead charges at submission, even if the reply is `blocked`.
3. Preserve the hold through uncertain progress. Revocation and timeouts cannot refund an unsettled operation. Delegation and handover must conserve the shared account. A new generation gets no new allowance merely by changing identity. If the issuer grants periodic renewals, specify which interval covers an operation that crosses a reset. Preserve its coverage until settlement.

Reserve an entire accepted promise up front when it requires guaranteed quota. If the protocol allows refusal at dispatch for insufficient live authority, use its declared outcome before submission. A resource estimate cannot invent a new refusal, retry or cancellation. A host that breaks a commitment after acceptance follows the [failure and recovery rules](environments.md#failure-and-recovery).

## Evidence and edits

The checker reconstructs events and reachable paths from the pinned inputs. Agents can suggest bounds, invariants, potential functions, layouts or schedules within scope. Replay their steps independently. First try existing summaries, local arithmetic and the simplest safe upper bound. Retain dependencies on code and providers even when value contracts are unchanged.

- **Established.** A checked upper bound fits the budget throughout its domain.
- **Refuted.** A legal execution exceeds the limit, or a checked lower bound establishes a violation on a reachable case.
- **Unknown.** Coverage is incomplete. In particular, a conservative upper bound above the limit only shows that this argument fell short.

Report the subject, scope, model, limit, best proved bounds, relevant paths and any witness. For a peak include what was live together. For a conditional result list the assumptions still needed. Keep source, release and live admission decisions distinct. A valid build may have to wait for a reservation. A refuted required budget blocks acceptance. If no requirement is refuted, an unresolved one leaves the decision `unknown` under the [ordinary evidence rules](verification.md).

Key reuse by the actual dependencies, including static bindings, recursive groups, relevant formulas, target layout, optimization facts and overlap assumptions. A tighter budget can reuse an established upper bound. A new layout may invalidate storage evidence while leaving source counts intact. A more efficient implementation can preserve every value and still violate a phase limit. Recheck budgets independently of [behavioral preservation](changes.md#what-preservation-means).

An agent can tighten a proof or choose another authorized plan without asking for a larger budget. Route changes of requirements through the existing task and policy rules. No approval discharges a missing fact.

Begin with reference counters and replayable bounds for pure code. Then qualify native storage and work models, followed by service accounting and live enforcement. Keep the [revision B profile](../compiler/readme.md) fixed. The counters are for evaluation and evidence. A release can omit instrumentation when its guarantees and any required live enforcement still hold.
