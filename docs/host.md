# Apace 0 · Host interface

Design draft for [APX](apx.md), the [installer](installer.md) and a first service on Abide. The [worked cases](host-examples.md) exercise a pure call and a writer that changes owners during a partial reply.

For working examples, [run the counter](../apps/author/live/readme.md) or [reload the writer](../apps/author/live/readme.md#reload-a-writer). The native host can [verify a state conversion](../apps/author/live/readme.md#try-a-state-migration), finish an outstanding write under the original code and transfer the remaining output. It calls [native images](../compiler/live/readme.md) in the host process and implements one stream with ordinary Apace functions. The broader service interface below is a design draft.

**The host owns the work from admission through completion.** The program computes a result or describes a request. The host decides whether the request can reach a resource, accounts for what happened and keeps the right code available to finish.

Consider a writer offering `ok=12\n`. The stream confirms three bytes just as a replacement arrives. The host charges three bytes to the quota. The old writer still has cursor zero. Only after its resume and commit can the new writer take over at cursor three and offer `12\n`.

## Two sides of the interface

| Participant | What it can ask for | What it cannot supply |
|---|---|---|
| Local supervisor | Compare a deployment, prepare a specific installation, start, pause, replace or retire it | A trusted verdict just by naming an image |
| Caller or sender | Invoke one bound exchange or offer an ordinary message to one permitted route | A memory address, grant or code selection for the recipient |
| Program | Return an ordinary value or a checked request at a declared site | A live resource, provider, callback address or settlement |
| Adapter | Report a completion for its pending operation or signal a current readiness watch | Permission to enter the program or choose its next owner |

The supervisor and ingress operations below are logical host operations. Keep them outside the language and the program's addressable data. A target adapter implements the other side using checked entry points and value layouts. [APX 0](apx.md#calling-the-entry) defines the pure exchange. [APX 1](service-image.md) gives the writer a separate service convention. An APX 0 reader must refuse a service image.

## From an installation to a call

Use local handles bound to the issuing host, caller and permitted operation. A displayed handle is useful for diagnosis. Its spelling in a file or a message conveys no authority.

```text
inspect(installation, use, deployment)        → requirements and differences
prepare(installation, generation, use, plan)  → prepared | refused(reason)
abandon(prepared)                             → released | already_consumed
exchange(prepared, input)                     → refused(reason) | outcome
```

**Inspect** without running code or acquiring live rights. Resolve the [release selection](releases.md#what-identifies-a-release), entry and interface from the complete checked image. Compare them with the requested deployment. Show the required providers, effect slots, reservations, missing evidence and changes from the actual running release if there is one. Inspection reserves nothing.

**Prepare** under separate authority. Acquire a [store hold](installer.md#opening-and-removing-an-installation) on the exact set. Validate the current decision for the intended use. Match the machine, interface revision, feature set, actual providers and enforcement of the [execution environment](environments.md#resolving-a-build). Check the entire declared effect interface even if the next call would be quiet. Bind the preparation to the observed installation generation, plan, policy and authority dependencies. Record any reservations actually made and their lifetimes. Preparation can neither dispatch an effect nor take an existing owner's exclusive binding.

**Admit** at the point that `exchange`, activation or replacement accepts responsibility. Check caller authority and obtain stable inputs. Validate their representation and deployment limits. Reserve the complete plan, including result storage. Serialize the final checks of the installation, held bytes, release eligibility, time, provider state, grants, capacity and expected generation with the transition taking ownership. A competing withdrawal, removal or switch either precedes this decision or follows it. An implementation unable to establish that ordering must refuse admission.

A preparation is single use. Abandonment, expiry and admission compete to claim it once. On refusal release temporary resources. On success transfer the hold and reservations to the call or instance before exposing it. Bound outstanding preparations per caller. A preparation cannot keep a stale release eligible. Give each simultaneous exchange a separate invocation and private storage.

Return a reason with a refusal. Distinguish an unsupported interface, stale binding, missing permission, unqualified use, invalid input and unavailable reservation. A replacement reported as `waiting` has yet to attempt admission. Its preparation can expire while it waits. Recheck before trying again. Never infer that a call failed to enter just because the caller lost the reply.

### The exchange boundary

Accept a stable sequence of at most `N` bytes. An empty sequence is valid when `N = 0`. The host supplies the actual length. Never accept a second, caller-selected value for `used`. Refuse oversized input before entry. Apply any narrower deployment window explicitly. A source precondition can still fail on an input inside that window.

1. Use precisely the held text and validated entry. Give text read and execute permission only. Provide fresh, separate, non-executable workspace and return stack under the [APX calling convention](apx.md#calling-the-entry). Check the full aligned placements. A free-byte total cannot establish placement.
2. Zero the workspace. Copy the prefix into the input slot, leave its tail and padding zero and store the length. Keep host control state, obligations and output storage out of reach. Enter once. The image receives no service slots, system interface or ambient authority.
3. On return validate the exit path and read the full status and count words before narrowing or copying. Require a status through 255 and a count through `M`. Copy exactly that prefix into a caller-owned result. Publish the status and result together. Release the invocation's storage and hold after the last access. No borrowed workspace address escapes.

| Outcome | What the caller may rely on |
|---|---|
| `refused(reason)` | No entry. Identify the failed binding, stale generation, authority, input window or reservation. |
| `returned(status, bytes)` | A normal result, including a nonzero status or an empty prefix. |
| `outside_domain` | Entry requirement failed at trap 67. No body result. |
| `fault(code, site)` | A designated trap 68 through 71. Stop this invocation and withhold all result bytes. |
| `host_failure(reason)` | Unexpected exit, invalid representation or broken host guarantee. Withhold the result and isolate any uncertain work. |

The outer outcome and inner status have different types. Returning status 69 is an ordinary answer. Trapping at the guarantee site is a fault. A process adapter can decide how to deliver a result. The [foreign span adapter](foreign.md#calling-a-pure-export) has its own output capacity and publication rules.

Require evidence or enforcement for instruction behavior, memory isolation, termination and the absence of unauthorized operations. A header and page permissions alone cannot establish those properties. A violated assumption or an outcome contradicting a required proof suspends affected reliance pending investigation. Preserve the image identity and diagnostic location. Never resume at a faulting instruction.

## A service on Abide

Bind a finite deployment of [service instances](concurrency.md#service-instances). Each instance owns one committed state, ordered inbox, set of effect bindings and completion place outside its inbox. Give it one executing phase at a time. Its identity survives moving workers and replacing code.

### What the image must describe

These typed calls define the service interface. `M` is a message, `S` the state and `R` the turn result. Each request site has its own argument, saved value and reply types. The [writer frames](service-image.md#calling-one-phase) give one concrete encoding.

```text
turn(message M, state S)     → done(R) | issue(site, arguments, saved)
resume_site(saved, reply)    → R
commit(state S, result R)    → next(S, complete | again | fail)
```

Bind each entry to its concrete definition, type arguments, behavior bindings, calling convention and checked representation. For each `issue` site bind the slot position after forwarding, protocol revision, limits, operand layouts, saved value layout and exact resume entry. The host resolves the site through that bound table. A dynamic site tag must belong to the selected turn and be justified by the checked control flow. No arbitrary slot lookup or executable pointer is an argument.

Expose only ordinary inputs and separate bounded output storage for each call. Validate the tag, lengths, active fields and the whole indicated range before acting. Capture a stable request and saved value before releasing scratch. The program can neither retain a native stack across the wait nor edit committed host state in place. The pure resume receives only its saved value and one checked reply. It cannot issue another request.

The deployment supplies the initial state, routes, capacities, [provider requirements](providers.md#matching-a-provider), phase bounds and any accepted migration contracts. Check the initial and successor invariants. For a replacement name the exact old and new interfaces and any pure state conversion. Keep live grants, native callback context, credentials and queue ownership in the host.

### Supervisor and ingress operations

| Operation | Success and refusal boundary |
|---|---|
| `activate(prepared, bindings)` | Commit the instance, fresh owner generation, exclusive bindings, initial state, reservations and routes together. On refusal open no route. |
| `post(route, message)` | Validate the channel and stable message. Atomically check the current grant, admission and capacity. Reply `denied`, `closed`, `full` or `enqueued` in [that order](concurrency.md#messages-and-capacity). |
| `pause(instance, owner)` | Close admission and prevent new starts. Let the current phase, settlement, resume and commit finish. Report what still prevents transfer. |
| `drain(instance, owner)` | Close admission and continue permitted work through completion. A provider can keep the drain waiting. |
| `replace(instance, owner, prepared, bindings)` | At a paused boundary transfer all duties together or leave the old owner in place. |
| `reopen(instance, owner)` | Recheck authority and live obligations before resuming the old owner and admitting new work. |
| `retire(instance, owner)` | Require closed admission, no executing phase or unfinished obligations and confirmed provider release. Invalidate remaining bindings and release holds. |
| `status(instance)` | Return a consistent, authorized view of the current generation, admission, outstanding work and reason for any wait. This observation cannot authorize the next action. |

Use the [foreign ingress checks](foreign.md#inbound-messages) before attempting a post from a byte transport. Keep decoding failure and an excluded input distinct from a full inbox. On success assign a work ID and pin the meaning and position of the message. A claimed head still takes a place. Delivery of a completion always uses its separate reserved place.

### The identities checked at dispatch

| Identity | What a match establishes |
|---|---|
| Installation generation and selected build | Which immutable code and checked use were admitted |
| Instance and owner generation | Which worker claim can publish state or start a phase |
| Binding generation, resource and provider channel | Which live rights and adapter apply to this slot |
| Work ID | Which accepted message still needs an outcome, even across replacement |
| Operation ID | Which one submission a completion could settle |
| Watch ID | Which readiness wait a signal could release |

Keep these identities distinct. Compare both the origin and the identity of each notification before interpreting its payload. Never reuse a ticket while an old reference can reach it. Protect the callback lookup even after retirement. A readiness signal for a previous wait on the same stream is stale.

## One turn across a wait

1. **Start.** Claim the current generation and oldest message. Run `turn` against the last committed state. A `done` goes straight to commit. For `issue`, resolve the site, normalize the request and check the actual arguments. A bad site or out-of-range request is a fault before dispatch.
2. **Submit.** Reserve for every allowed outcome. Record the original binding, operation ID, work ID, exact code, request, saved value and continuation before an answer can arrive. Serialize final rights, exclusivity, range and [quota checks](resources.md#reservations-and-quotas) with submission. A known refusal before submission can produce the protocol's `denied`. Never report a denial after the resource may have acted.
3. **Settle.** Ignore stale identities and duplicates. Validate the matching answer against the actual request. Claim the pending operation once, account for confirmed progress and record the reply in the completion place. A timeout is still pending. Quarantine a matching impossible reply, preserving uncertain progress, holds and backing. A later notification cannot silently clear that stop.
4. **Resume.** Only the [scheduler](concurrency.md#the-reference-scheduler) can claim the recorded answer and run the original resume. An inline callback can record an answer before submission returns. It cannot reenter the instance. Release the start phase before dispatching resume, including for an immediate denial.
5. **Commit.** Run the pure commit function. Publish state, head disposition and scheduling changes together. `complete` releases the head, `again` retains it and `fail` stops the instance with its work preserved. A resume or commit fault leaves confirmed external progress recorded and the last committed state available for reconciliation. Never repeat the external action to repair a fault.

For `blocked`, arm a fresh readiness watch and recheck the stream before parking. Retain an observation racing with commit. The wait gates the next start, never the required resume. Keep request backing until the adapter confirms release. If settlement and release can occur separately, budget and track both.

## Changing owners

Prepare the candidate without disturbing the old owner. Compare the actual running contracts, state, message meanings, slot limits, provider guarantees and storage requirements. Refuse a wider request before pausing if its grant is insufficient. Check capacity for both generations and migration scratch during overlap.

Close the affected routes and pause new starts. A pending operation, recorded answer awaiting commit or executing phase prevents transfer. An idle instance, a committed partial head or a parked writer can transfer. Recheck the actual state at this boundary. A preview taken before the last write settled cannot supply the cursor.

In one transition move the [entire obligation](concurrency.md#cancellation-and-upgrades), including the ordered backlog, claim status, accepted meanings, readiness watches, resource restrictions and remaining quotas. Commit the new code hold and state, change owner and binding generations, invalidate old claims and publish the new routes. Do not lose a racing wakeup. Release the old hold only after its last user is gone. Failure leaves the previous owner responsible. A rollback has the same requirements.

The [host evidence model](host-evidence.md) checks this transition for two generations of the same writer. In the [worked handover](host-evidence-examples.md#a-wakeup-crosses-the-transfer), the old owner parks with a wake already latched. Only the new owner may act on it after transfer.

Removal or lost qualification closes affected new admissions. Revoking a resource blocks further submissions through it. Neither event cancels a submitted write. Settle it against the original binding. If the pinned code can no longer be trusted to finish safely, retain the recorded outcome and stop for recovery. Never send the answer to a replacement chosen after submission.

This interface assumes a running host. Lost contact with a worker or provider cannot establish nonexecution. Keep uncertain work isolated. [Recovery after host loss](recovery-examples.md) needs a separate agreement with the provider about durable identity, progress and release.
