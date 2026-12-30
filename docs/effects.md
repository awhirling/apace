# Apace 0 · Capabilities and effects

Proposed extension to the [pure execution model](execution.md). The [worked cases](effect-examples.md) cover reading source bytes, sending a reply and replacing a service between writes.

**A capability answers “which resource may I use?” An effect answers “what can this invocation do to it?”** A function can request a write to its reply stream without gaining the ability to open a connection, read from the stream or choose a different destination.

Keep ordinary functions pure. Give an effectful entry point one bounded **turn**. It either returns immediately or requests one external operation and names a pure function to finish the turn with the answer. A service performs many turns. The host can run them in a tight native loop.

## Three separate decisions

| Decision | Controlled by | Example |
|---|---|---|
| What may the agent change? | The [issued task](changes.md#from-request-to-task) | Optimize how a reply is prepared. |
| What may the program request? | The checked contract | Offer up to six bytes to the reply stream in a turn. |
| Which resource can it actually use? | The host that owns the resource | Write to the connection for this client. |

Source can name a **slot** such as `tx`. At activation the host binds the slot to a capability for a particular resource, operation and limit. The binding also records the current owner and generation. A slot name, function ID, file path, address or saved trace cannot supply a capability. Slots can appear only in declarations, request descriptions and explicit forwarding maps. A program cannot store one in an array, return one to a caller or choose one by numeric index.

The host obtains authority from its environment or a parent that already holds it. Delegation can restrict the resource, rights, range, lifetime or budget. It cannot increase any of them. A child cannot restore a revoked parent or reset a shared budget by delegating again. Account for aliases of one underlying resource when granting exclusive access. A stream has one active writer in this draft.

Check every required binding before activation. Refuse a missing or insufficient grant. Restrict a wider grant to the declared interface. Recheck the live owner, generation, rights and remaining limits at dispatch. Revocation stops new submissions. Work already submitted retains its identity and must be settled. Use a fresh generation on rebinding so an old submission cannot acquire the new owner's authority.

The host and its adapters are trusted to enforce this boundary and report outcomes faithfully. A native implementation needs an enforced path to external operations. An unchecked foreign call or direct device access would bypass the model. The source checker alone cannot establish the behavior of an arbitrary executable or device. Record [what each native provider must guarantee](foreign.md#native-providers-and-trust) and how the deployment enforces or justifies it.

## Declaring a turn

Add an optional `effects` field after `out` in the [function contract](graph.md#what-gets-an-identity). Omitting it means pure. A nonempty field names ordered, distinct slots. These two examples are alternative interfaces.

```lisp
(effects (tx (write 6)))

(effects (source (read_at 4096)))
```

The numbers are positive `u32` limits written as decimal counts. The write limit bounds the bytes offered in one request. The read limit bounds the addressable window. Cumulative quotas belong to the host and survive repeated turns. State [what each quota charges](resources.md#reservations-and-quotas). For a write, offered bytes, submitted requests and confirmed progress are distinct quantities. Slot names are local. Bind them by position, with the operation and limit included in the signature.

A turn takes and returns ordinary values. It can call pure helpers, use local regions and run bounded loops to prepare an action. Its final expression uses one of these forms, possibly under `let`, `if` or `match`.

| Form | Meaning |
|---|---|
| `(done value)` | Return the value with no external request. |
| `(issue slot operation (resume k saved))` | Evaluate the operation arguments and saved value in order. Submit the request. On a settled answer invoke the pure function `k` with `saved` and that answer. Its result completes the turn. |
| `(forward f (slot_a slot_b) arg)` | Transfer the rest of the turn to a statically bound effectful helper, mapping the listed slots to its parameters in order. Supply its ordinary arguments after the mapping. |

All preparation expressions are pure. Only the selected terminal form runs. `issue` and `forward` cannot occur in an argument, a loop body, a specification or an ordinary `call`. The caller of `forward` has no remaining computation. Its postcondition still applies.

Resolve `f` and `k` by the usual `use` bindings. The resume function accepts exactly one saved value and the protocol's reply type. Its output must match the turn's output. It cannot issue another request. Save only ordinary values. No loan, owner, slot, callable address or local block number can escape in the saved state. The host retains the resume ID, its [concrete type arguments](generics.md#ownership-and-effects), any [behavior bindings](behavior.md#runtime-data-and-authority) and the original snapshot until settlement.

Include forwarding and resume edges when checking the full call graph. Reject cycles involving either kind of edge. Turns can call [terminating pure helpers](recursion.md#finding-a-group) outside the interaction itself. Derive possible operations from both arms of each branch and the contracts of forwarded callees. Each mapped slot must support the callee's operation and limit. The callee sees only its own declared limits, even when the caller has wider rights. Forbid duplicate mappings of an exclusive resource. Check the callee's input requirements and output type. Translate its requests back to the caller's slot positions when checking the caller's guarantees. An undeclared operation is a static error even in a permanently unselected arm.

This is an upper bound. The postcondition can require a particular request on particular inputs. A function that silently skips a required write can stay inside its bound and still fail verification.

## Operation protocols

Start with stream output and bounded input. The [concurrency extension](concurrency.md#messages-and-capacity) adds typed inbox admission through `post`. Each versioned protocol defines a request, all possible settled replies and the external change each reply certifies. The protocol definitions are independent of the implementation being checked.

### Stream output

`(write bytes start count)` selects a nonempty range of a byte array or immutable byte slice. Offsets and counts are `u32`. Require `start ≤ length`, then `count ≤ length − start` and `count ≤ slot limit`. The adapter receives exactly the selected bytes in order. A [frozen vector](dynamic-ownership.md#reclamation-and-sharing) supplies an ordinary slice. Keep its backing or an immutable copy of the selected bytes until settlement. Normalize either representation to the same request.

| `write_reply` status | `progress` | What is known |
|---|---|---|
| `advanced` | 1 through the offered count | The stream accepted exactly this prefix. Only the suffix remains. |
| `blocked` | 0 | No byte was accepted. Wait for readiness before a new attempt. |
| `closed` | 0 | No byte was accepted by this attempt. The stream has terminated. |
| `denied` | 0 | Dispatch was refused before submission. No byte was accepted. |

`(status r)` returns a `write_status`. `(progress r)` returns a `u32`. The additional status value `idle` is available to a program that finishes without a request. It is never an adapter reply. Acceptance describes the local stream boundary. It makes no promise about consumption by a peer.

If a stream accepts a prefix and then closes, settle the prefix first. Report closure on the next attempt. An uncertain byte count cannot be reported as `blocked` or `closed`.

### Bounded input

`(read_at i)` requests one byte at a `u32` offset relative to the bound window. Require `i < slot limit`. The host validates its own base and extent before translation. The slot grants no path lookup, cursor mutation or write access.

A `read_reply` carries one of four `read_status` values. `data` makes `(octet r)` available as a `u8`. `end`, `failed` and `denied` carry no byte. Reading a missing payload faults. `(status r)` selects the tag. The read itself is observable even when its payload is discarded. Two requests at the same offset may receive different answers unless a stronger source contract establishes stability.

The reply types are ordinary, immutable protocol values with structural equality. A `write_reply` contains a positive `u32` count for `advanced` or zero for every other status. The outstanding request imposes the additional upper bound on progress. A `read_reply` contains exactly the payload specified by its tag. The protocol determines the type of status constants such as `denied`. Only the host can settle an outstanding operation. Passing a value to a pure helper during a test has no authority to settle anything.

## Dispatch and settlement

Serialize turns for one service instance. At most one operation may be outstanding per instance. A turn's preparation, the external wait and its pure completion are distinct. Only the two computations have a termination guarantee. The [scheduler](concurrency.md#the-reference-scheduler) can run other instances throughout the wait.

1. **Prepare.** Check the entry requirements and evaluate all operands, including saved state. Validate the request and reserve the resources needed to retain it and process its reply. A fault here leaves the resource untouched.
2. **Submit.** Record the snapshot, owner generation, slot, normalized request, resolved resume reference, saved value and a fresh operation ID. Serialize the final authority check and submission with revocation and transfer. A refusal before submission settles with `denied` without contacting the resource. Once submitted, the resource and any retained bytes are unavailable for reuse.
3. **Wait.** Match completion to that operation and its original binding. A timeout, cancellation request or lost notification alone says nothing about progress. Keep the operation pending. A confirmed cancellation needs a protocol-defined outcome with known progress. Otherwise keep the resource unavailable.
4. **Settle.** Ignore notifications for a different binding, a different operation or an already settled operation. Validate the matching reply, claim the pending operation once and run the pinned resume function. Commit its result to the service state before allowing another turn. An impossible reply or a fault after submission stops further use until reconciled. Never rerun the external action to repair a failed check.

`blocked` settles the attempt and leaves a readiness condition on the stream. The host must observe readiness before another write. Readiness itself guarantees no progress. `closed` prevents further writes. A timeout with unknown progress leaves the original attempt unsettled, including any outstanding quota hold. A checker's `unknown` verdict is a separate matter and never changes a live operation.

The host may complete an operation immediately using the same rules. A [foreign callback](foreign.md#outbound-requests-and-completions) supplies a notification for validation. It cannot invoke the resume function directly. No persistent log or heap allocation is required per call. These rules assume a running host. They cannot guarantee exactly-once delivery across a crash or force an unresponsive device to finish.

An optimizer may fuse pure work or specialize the adapter. It must preserve which request is made, its arguments, its order and the response used to choose the next action. It cannot speculate a read, merge two writes or repeat an operation on a cache miss.

## Checking without live access

For an admitted input, pure preparation selects one normalized request or silence. A write request contains the slot position, operation and exact offered bytes. A read contains the slot position, operation and relative index. Host IDs and array layout are absent. Given the same input and same legal reply, completion is deterministic.

In a turn's `ensure`, `(quiet)` means silence. `(requested slot operation)` compares the normalized request with the stated one. It is false on silence or a different operation. The name `reply` is available only on paths establishing the matching request. Use the usual short-circuit rules. The checker must establish all of the following.

- For every admitted input, preparation is defined and the chosen action respects the slot declaration.
- For every legal reply to that action, the resume requirements hold, completion is defined and the postcondition holds. Silence needs one check with no reply. Pending work has no completed result.
- The postcondition itself is defined for every permitted request or silence, every corresponding reply and every typed output, including outputs the body never returns.

Use a model adapter for tests. Replay first compares the next request with the recorded one, then supplies its answer. Stop at the first difference. A replay demonstrates one history. Universal claims still require [sufficient evidence](changes.md#evidence-and-speed). Keep real capabilities and sensitive payloads out of diagnostics and reusable test data.

## Comparing revisions

Use [exact preservation](changes.md#what-preservation-means) at a protected turn, including its interaction with the environment. A pure helper can have a different rule. Its caller must still meet every turn obligation outside an authorized `replace_turn` case. An observer of the final result cannot hide a change in requests.

| Compare | Required agreement |
|---|---|
| Interface and domain | Same slot positions, protocols, limits, ordinary types and admitted inputs |
| Allowed behavior | Same permitted combinations of request, reply and result, including silence |
| Actual behavior | Same first request or silence. For a common request, compare the results for **each same legal reply** on both sides. |

Compare requests before choosing replies. The same output bytes eventually delivered in different chunks may expose different intermediate failures. Checking only the final result or only the list of operations misses this. Repeating the comparison at each reachable service state covers finite histories when the driver and state relation are also preserved.

A task may specify an exact [change to a turn](effect-examples.md#changing-the-write-size) within its existing authority. A pure result exception alone cannot authorize an external action. Adding a slot, changing a resource binding or widening a grant needs a separate interface or deployment decision under project policy. Group related decisions at the task boundary. Ordinary helper edits and individual runtime operations need no new human approval.

Cache checks against the relevant contracts, slot mappings, protocol versions and proof dependencies. Invalidate affected callers when a private helper's requirements change. Keep live grants and pending-operation status out of the source cache. Building, verifying and replaying fixtures require no live resources or AI.

## Replacement and device access

The first handover rule waits for a boundary between settled turns. Stop admitting new work to the old instance, settle outstanding operations and transfer the resource, current state and unfinished commitments together. Preserve readiness conditions, remaining quotas and any restrictions on the grant. Validate the new owner's permissions and invalidate the old binding in the same transition. Until transfer the old instance can resume. After transfer a stale submission must fail. See the [partial reply](effect-examples.md#replacing-the-service).

Future device protocols need explicit access widths, alignment, ordering, resource aliases and completion rules. A read that clears a register needs a different contract from `read_at`. A device retaining memory needs [exclusive ownership of the affected range](memory.md#hardware-and-replacement) until release is confirmed. Multiple outstanding requests in one instance, device mappings and transfers of unresolved operations remain outside this extension.
