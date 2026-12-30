# Apace 0 · Concurrency and scheduling

Proposed extension to [execution](execution.md), [ownership](memory.md) and [effects](effects.md). The [worked cases](concurrency-examples.md) use two writers, competing senders and an allocator.

**Run independent services concurrently. Give each service one owner of its state and at most one active turn.** A writer waiting for a client keeps its place in the conversation and releases the worker. A second writer can use that worker immediately.

There are two ways to use more than one core. A pure computation can split work and join the results. Services can make progress independently and exchange messages. Only the second introduces observable scheduling choices.

## Parallel expressions

`(par left right)` produces the same ordered pair as `(pair left right)`. Both operands must be pure and independently executable. They use the same snapshot. The parent continues only after both have finished.

- Both arms may read ordinary values and share existing read-only views. Keep their loans alive through the join.
- If either arm moves an owner, the other arm cannot use that owner, even for a read. Split first to give the arms disjoint ranges. Combine their remaining ownership facts at the join. Apply the usual rules for [linear pairs](memory.md#checking-a-body).
- Preserve left-to-right fault priority in diagnostics. A faster right arm cannot hide a fault in the left. Neither arm can issue an effect, escape the join or change the parent's control flow.

The compiler can run the arms serially. A worker waiting for a child must be able to execute that work itself. Nested `par` must finish with one worker and a finite work queue. Check stack and scratch budgets for the chosen lowering, including simultaneously live storage when the arms overlap. The [two-search case](resource-examples.md#two-searches-on-one-stack-budget) shows why total work and peak storage can change independently.

## Service instances

A service instance has a stable runtime identity, a current owner generation, private state, effect bindings and a bounded first-in, first-out inbox. Several instances can run the same code with different state and grants. Workers are interchangeable. Moving an instance between workers changes none of these facts.

Start with a finite set of instances in a checked deployment plan. The plan names two functions by [definition ID](graph.md#what-gets-an-identity) with any [concrete type arguments](generics.md#ownership-and-effects), a message type `M`, capacity, state type `S`, initial state and binding requirements. Only the host can supply the live grants. Validate every route against the destination message type. Reject incompatible endpoints and duplicate exclusive grants before starting workers.

| Function | Inputs | Output |
|---|---|---|
| Turn | Current message `M` and committed state `S` | A result `R`, possibly after one external answer |
| Commit | Previous state `S` and result `R` | `(pair S disposition)` |

The turn may be pure or [effectful](effects.md#declaring-a-turn). The commit function is pure. All three types are ordinary values. The first dispatch claims the oldest message and retains it until the commit decision releases it. Every subsequent turn for that message sees the same message and the last committed state.

| `disposition` | Atomic action with the new state |
|---|---|
| `complete` | Record completion, remove the head and release one inbox place. The next message can start. |
| `again` | Keep the same head. Schedule another turn when eligible. |
| `fail` | Stop this instance, report the failure and preserve the head, state and remaining work for its supervisor. |

Commit publishes the state, disposition and queue transition together. No arrival can observe a half-committed result. Commit cannot undo a submitted effect. A fault or impossible adapter answer stops the instance under the [settlement rules](effects.md#dispatch-and-settlement). Stopped instances refuse new admissions. Never retry a turn merely because its worker was interrupted.

Check the initial state and each reachable transition. Every admissible message must satisfy the turn's requirements when it reaches the head. Every possible result must satisfy the commit requirements. The successor state must support the retained head or the next admissible message as appropriate. An inductive invariant can establish this without enumerating all queues.

## Messages and capacity

A new effect slot `(post M)` grants admission attempts to one inbox accepting `M`. The operation `(post value)` sends an immutable value. Multiple producers can hold separate grants to the same inbox. A grant gives no right to inspect the receiver, remove messages or control its scheduler. Apply the same authority, forwarding, replay and request comparison rules as for [other operations](effects.md#operation-protocols). A normalized post includes the slot and complete payload.

At one atomic decision, validate the grant and generation, check whether admission is open, check capacity and, on success, append an envelope. The first applicable row determines the `post_reply` value. Both `post_reply` and `disposition` are ordinary enumeration types.

| Condition | Reply | Consequence |
|---|---|---|
| Missing live authority or stale binding | `denied` | No admission |
| Admission closed, including during a handover | `closed` | No admission |
| All places occupied | `full` | No admission |
| Otherwise | `enqueued` | The receiver now owes an outcome for this item |

Capacity is a positive count of **all unfinished messages, including the active head**. Claiming work frees no space. Reserve one completion slot per instance outside its inbox so a full inbox cannot prevent its own progress. A post never waits for space. The sender must handle `full` explicitly. The host neither retries nor grows the queue automatically.

The [deployment's storage plan](environments.md#when-to-reserve) must cover the backing of accepted messages, saved values and pending requests. A waiting writer still retains its head. The [two-reply example](environment-examples.md#a-partial-response-and-a-concurrent-edit) tracks this across a handover.

Successful admission fixes the payload, its interpretation under the receiving contract, its position and a unique work ID. The receiver may run before the sender observes `enqueued`. The reply confirms admission only. A caller needing the final result can arrange a separate reply channel with a correlation value and a capacity policy. Reposting a payload is a new operation. Duplicate delivery of one completion cannot enqueue it again.

Concurrent producers can win admission in either order. Once admitted, messages cannot overtake one another. Publish the complete payload before the receiver can observe its envelope. Immutable storage can be shared while retained. Local owners, views and capability slots cannot be sent. Exclusive resources change owners only through a checked host transfer.

## The reference scheduler

Use one logical ready queue. An instance can have one valid entry or one executing phase. An entry identifies the instance and generation. Claim the entry and the right to run together. Discard stale entries. Posting to another instance does not require the right to execute it.

One dispatch performs **one bounded phase**.

1. **Start.** Run the head's turn up to `done` or `issue`, including any forwarding. A pure return or `done` runs commit in the same phase. For `issue`, register the pending operation before the adapter can signal. Submit it and give the worker back.
2. **Resume.** When a matching answer has been recorded, run the pinned resume function and commit. A completion can schedule this phase only once. Even an immediate reply goes through the ready queue. It cannot reenter the running instance.

After releasing a phase or recording an event, determine eligibility in this order.

1. If a worker still owns the phase or the instance has stopped, enqueue nothing.
2. If an operation is outstanding, only a matching recorded completion makes the instance ready. Schedule resume even when a pause was requested.
3. Otherwise schedule a start when there is a head, no readiness wait and no pause. Closing admission for a drain permits starts.

Append a newly eligible instance at the tail. An existing entry keeps its position. One instance with a thousand messages gets one place. An empty, waiting, stopped or paused instance consumes no worker.

| Event | Scheduling rule |
|---|---|
| Message arrives while idle | Make the head ready. |
| Message arrives while running or waiting | Append only. The current head keeps its place. |
| Reply arrives during submission | Retain it in the reserved completion slot. On releasing the worker, schedule resume once. |
| A write settles as `blocked` | Commit the known progress. The actual adapter answer imposes a readiness wait before any new start, even if more messages arrive. |
| An operation remains unresolved | Keep the original turn pending. Readiness, cancellation and elapsed time cannot settle it. |

Serialize each transition that changes eligibility with the decision to enqueue. Publishing a completion must make its data visible to the worker claiming the resume. For readiness, arm the watch and recheck the condition before sleeping. Retain any racing signal for the current wait. Distinguish successive waits on one stream so an old notification cannot release a new wait. Readiness permits another attempt and promises no progress.

### Fairness and cost

With `N` live instances, a continuously ready entry can have at most `N − 1` other valid claims ahead of it in the reference queue. New arrivals join behind it. This assumes workers keep dispatching and the host services notifications fairly. Bound the work of ingesting events between dispatches so a flood of arrivals cannot starve ready instances.

This is a bound on dispatches. A finite loop can still monopolize a core for a long time. For latency-sensitive deployments require a checked upper bound on work per phase, including callees, both parallel arms, copies, queue operations and commit. Split expensive jobs into explicit chunks using `again`. Report missing cost evidence as `unknown` when a task requires a bound. Keep [phase and item budgets](resources.md#scopes) distinct. A writer can meet every phase limit yet spend unbounded total work on one message if the stream keeps returning `blocked`.

Workers may execute different instances simultaneously. A native scheduler can distribute queues if it preserves the required ordering and demonstrates its promised fairness bound. Preemption may pause a worker, but the interrupted phase keeps its exclusive claim. A preemption point is never permission to migrate a live stack into a new release.

## Cancellation and upgrades

A host with cancellation authority can withdraw a queued item by work ID only if its admission contract permits withdrawal. Serialize withdrawal with the first claim. If withdrawal wins, record `cancelled` once, release capacity and refresh eligibility. Once claimed, report `too_late`, including between turns of the same item. A protocol may define cooperative cancellation separately. A timeout alone never abandons accepted work.

To drain, close admission and continue servicing accepted work. To replace an instance, close admission and stop starting new turns. Allow an executing phase to finish and a pending operation to settle and commit. Pause at the next boundary. Other instances continue running.

Transfer the committed state, current head and claim status, ordered queue, accepted meanings, outstanding duties, readiness conditions, quotas and resource bindings together. Verify that the target can represent the work and that capacity covers the backlog. Rebind watches without losing a wakeup. Change generation and invalidate stale worker claims and grants atomically. If validation fails, the old owner retains the state and can resume.

For an immediate switch of a ready instance, replace its queue entry in place. A longer pause removes the entry so other work can pass. When the instance becomes eligible again, append it once at the tail. Neither path can run two generations together.

An admission racing the close either succeeds under the old contract and travels with the work, or receives a refusal. A group of mutually dependent instances needs a common cut. Close the affected routes together and account for every accepted message exactly once. The [partial reply case](effect-examples.md#replacing-the-service) still prohibits transfer while the write count is uncertain.

## Reproduction and change checking

Pure results remain deterministic. A concurrent service also depends on input order, arbitration between contenders, replies and readiness. The reference runner records the deployment and snapshot, claims, admission order, operation outcomes, cancellations and handovers. Replay with model adapters and stop at the first differing request or transition. A single global log is unnecessary during ordinary execution.

For a [preservation task](changes.md#what-preservation-means), check the same admissible inputs and environmental choices at corresponding states. Preserve the permitted and actual visible histories, including admissions, requests, confirmed progress, terminal outcomes and unfinished obligations. Apply this rule even if a pure helper may choose among several valid results. Match independent steps in either order only when they cannot affect each other's results, capacity, resources or required order. Internal worker assignments are invisible.

Check progress separately. A service that can repeat forever without finishing may preserve every finite safety check. For a required completion guarantee, state assumptions about the environment and prove a decreasing measure or another sufficient argument. Fair scheduling cannot make a stalled device answer or resolve a [cycle of services retrying full inboxes](concurrency-examples.md#fairness-without-progress). One successful replay cannot prove safety or progress for all schedules.

The first deployment model assumes a running host, fixed instances and fair dispatch. It makes no real-time deadline or crash recovery guarantee. Dynamic creation, priorities and multiple outstanding operations within one instance would each need additional admission and scheduling rules.
