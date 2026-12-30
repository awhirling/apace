# Apace 0 · Execution environments

Design draft for the [general compiler](compiler.md). The [worked cases](environment-examples.md) take one reply builder from a fixed workspace to a proposed web service on Abide. The [revision B compiler](../compiler/readme.md) keeps its Linux x86-64 adapter.

**An environment determines where a program can run. On the same admitted inputs, a pure function must give the same answer everywhere.**

For a service, compare runs under the same external choices, including arbitration, readiness and replies. Preserve the required [visible histories](concurrency.md#reproduction-and-change-checking) and check progress separately. Changing the worker count can change the order of arrivals.

A pure function can build a line of text with a [growable vector](dynamic-ownership.md). A small controller can give it a fixed destination. A service can use a pool and retain the line while a write is pending. Neither version of the function needs a host name, a pointer width or permission to write to a connection.

## What varies independently

| Decision | What to pin | Example |
|---|---|---|
| Source | Snapshot, language rules, selected entry IDs, [concrete type arguments](generics.md#from-source-to-concrete-code), [behavior bindings](behavior.md#graph-execution-and-builds) and protocol versions | Build a line, or build and deliver it |
| Target | Instruction set, enabled features, address model, byte order, layout, calling convention and image format | x86-64 with the bootstrap layout |
| Host | Entry, exit, fault, I/O and synchronization adapters with their versioned guarantees | Linux process, freestanding caller, Abide service or model runner |
| Runtime | Concrete implementations of required facilities and the assumptions they rely on | Caller storage, an arena, a reclaiming pool, a serial or parallel scheduler |
| Deployment | Entry constraints, instances, routes, queue sizes, limits, resource requirements and isolation | One writer per client with a two-place inbox |
| Policy | Issued preservation rules, required evidence and decisions reserved for review | Require a phase work bound for the writer |

A convenience preset can select compatible settings. Expand it to explicit versioned inputs before checking or caching. A sandbox can use native instructions. A freestanding component can provide an allocator. A service on Abide gets only its declared interfaces. No preset supplies a grant or weakens [publication checks](changes.md#project-policy-and-modes).

Keep the source graph portable. An ordinary function cannot inspect the host, available RAM, allocator state, worker count or build mode. Give a function data if its answer should depend on a choice. Use an [effect protocol](effects.md#operation-protocols) if learning the answer requires an external observation. Protocol-defined byte order and fixed integer widths survive a change of native layout.

## Resolving a build

The driver receives the requested roots, target and deployment requirements separately from source. The host and runtime descriptions list what they can provide. A requirement says what must hold at an interface. A provider must say how it meets that requirement and which assumptions remain trusted. Match on the complete versioned meaning, including limits and possible replies. A matching label is insufficient.

1. **Validate the snapshot.** Resolve and check all definitions, even unreachable ones. Apply [source decisions](compiler.md#from-source-to-a-decision) independently of a particular installation.
2. **Find the work.** Start at the selected entries, including every instance's turn and commit. Follow calls, forward mappings and resume targets. Include reachable type shapes, contracts needed at runtime and message routes. Preserve slot positions through forwarding. Check every declared slot even if this body happens to stay quiet. A separate unselected service adds no grants to a pure build.
3. **Choose implementations.** Work from typed blocks and their source paths. Select storage, calls, scheduler and adapters. A serial implementation of `par` is valid if it meets the work requirements. A vector with a proven bound can use caller storage. Record any fact used to omit code, storage or checks. Validate the selected implementation against all reachable paths, including faults required in a diagnostic build.
4. **Check the result.** Produce an image and [build record](compiler.md#reproducible-builds) with resolved inputs, required slot interfaces, resource bounds by phase, provider identities, evidence and remaining assumptions. Check target arithmetic, protocol coverage, budget and isolation claims separately. An incompatible target can still leave a valid source decision.
5. **Activate.** The host verifies the chosen artifact, deployment and actual reservations. It checks current generations, grants and competing uses together before admitting work. Bind only the declared rights. Live resources and credentials stay outside the graph, image and proof cache. Check authority again at dispatch.

A program may require a protocol for which no adapter has been selected. Report the root, use path, slot and missing guarantee. The driver cannot fix that by deleting the operation, returning a fabricated failure or selecting a more powerful host behind the issuer's back. A model adapter can supply every legal reply for offline checks. It cannot satisfy a deployment that needs a real stream.

Keep the runtime as small as the selected operations permit. For each provider, include its own requirements until the build accounts for every dependency. For example, a pool using a host mapping operation must declare that dependency and obtain its storage under the reservation. A freestanding build can supply the same pool with a caller-owned range. Neither implementation gives application code a slot for mapping memory.

### Crossing the entry boundary

For [foreign interfaces](foreign.md#binding-an-endpoint), bind a specific endpoint and representation before reading arguments. The entry adapter validates the representation and the deployment's input window before running specialized code. Check lengths, tags, reachable ranges and alignment before dereferencing host data. For shared input, establish stability for the whole read lifetime or take a coherent copy. Validate any required separation between input and writable workspace. A malformed frame and an exceeded deployment window are distinct admission failures. A valid source value outside an entry's `require` follows the [ordinary call rules](execution.md#what-a-call-means).

Describe how each escaping value reaches the caller. A caller-owned destination stays reserved through its last read. A host-managed result needs a release operation in the host interface and a bound on outstanding results. Charge that storage even between invocations. Release ends the host's right to read it. An adapter that cannot enforce that lifetime must copy into storage controlled by the recipient before reuse.

## Accounting for memory

The [resource accounting rules](resources.md) define how to combine costs, check budgets and account for live commitments. Keep three quantities separate for memory.

- **The program's limit** is an ordinary value, usually a count of elements. It determines observable answers such as whether a push fits. A deployment cannot silently substitute a smaller count.
- **A storage bound** describes a particular implementation. Derive it from admitted inputs, the chosen representation, possible overlap and reachable states. State whether it is for one invocation, one instance, a worker or the whole deployment.
- **A reservation** is the host's commitment to supply storage for the accepted work. It has an owner, lifetime and release condition. A number passed to a function gives it no authority over that storage.

Use exact arithmetic for planning. For each pool and each reachable point, account for all simultaneously live backing allocations, including padding, allocator metadata and storage awaiting reclamation. Add the frames, work queues, adapter and runtime space assigned to that pool. Check the peak against the usable reservation. A total byte count alone cannot prove that an aligned allocation of the required shape can succeed. Supply a placement, a size-class or arena argument, or another checked provider guarantee covering fragmentation.

For a shared allocation count the underlying bytes once in the physical pool, with a life extending to the last user. Separate client quotas must still cover what each may retain. Charge the full backing to each retaining client unless a checked accounting scheme assigns and transfers that duty. Moving a descriptor cannot release a charge while another user relies on it. Account separately for the transient overlap of old and new storage during growth, compaction and replacement.

A conservative bound can add costs that never overlap. If that estimate exceeds a budget, try a tighter argument or another implementation. A large estimate alone is no counterexample to a peak claim. If the selected provider actually requires that much space up front, its reservation must fit.

### When to reserve

| Boundary | Storage that must already be covered |
|---|---|
| Standalone invocation | Validated arguments, computation, result and the promised lifetime of its backing. A host can choose a checked plan using actual input sizes before it accepts the call. |
| Start of service admission | Every allowed queue occupancy including the active head, committed state, scheduler data and a completion place outside the inbox. Include the work needed to serve admitted messages. |
| External submission | The request, saved values, pinned code and data, any legal completion, resume, commit and their overlap with the old state. |
| Handover | The old obligations, candidate state, migration and any copies needed until exclusive transfer succeeds. |

A reservation may be a reusable guarantee across many turns. Do not reserve the same storage twice for phases that cannot overlap. Count all workers that can overlap, and all waiting instances even when no worker is running. A suspended computation can retain more storage than an active one. For a cumulative allowance, carry [spending and holds](resources.md#reservations-and-quotas) through submission, settlement and handover.

For an internal [`post`](concurrency.md#messages-and-capacity), the receiver must be prepared to honor every legal admission. A vacant inbox place cannot turn into `full` because a backing pool ran short. Establish a bound on the messages that can arrive, including retained backing, or provide a copying plan and reserve its cost. If a deployment needs byte-based backpressure visible to senders, define a protocol with that behavior explicitly.

An external adapter can negotiate a smaller page or decline work **before** acceptance under its own declared admission contract. If the choice affects a checked interaction, expose it in the inputs or trace. Once work has been accepted, preserve its terms. A request for additional host resources during execution would be an explicit effect with defined outcomes. This draft requires no such effect.

## Failure and recovery

| Observation | Consequence |
|---|---|
| A logical collection limit is reached | Return the specified value and successor owner. The caller can choose another page or report the limit. |
| An operation is invalid, such as reading past the initialized prefix | Apply the ordinary [fault rules](execution.md#what-a-call-means). A reachable fault blocks acceptance. |
| A mandatory bound lacks evidence | The claim is `unknown`. Identify the missing bound or provider guarantee. |
| A layout cannot fit or a required provider is absent | Report a build limitation for this choice. Keep the source and other viable builds available. |
| The host cannot honor the checked plan or bind the required rights | Refuse activation or new work at the appropriate admission boundary. Leave existing obligations with their current owner. |
| A provider breaks a reservation after acceptance | Report a host failure. Stop affected dispatch, retain the last committed state and quarantine uncertain work for reconciliation. Never manufacture `none`, `blocked` or permission to retry. |

For an operation already submitted, follow [settlement](effects.md#dispatch-and-settlement) even after cancellation, revocation or timeout. A provider lost in a crash may be unable to retain state. Recovery across host loss needs a separate durability contract.

## Changes and reuse

Compare behavior on the protected domain under the [issued rule](changes.md#what-preservation-means). Preserve normalized requests, obligations and visible histories for services. A faster implementation may change internal storage without changing these answers. A deployment with smaller input limits cannot establish preservation over the old domain.

Track the facts each decision used. A different alignment can invalidate layouts, memory bounds and native evidence while leaving an arithmetic lemma intact. A different scheduler can change overlap, progress and latency obligations. A changed protocol can invalidate the source reasoning for every affected slot. Recheck current grants, remaining quotas and live work at [handover](concurrency.md#cancellation-and-upgrades) even with identical code.

Keep routine storage choices inside already authorized limits. Return a failed claim and its dependency path to the agent. It can shorten a lifetime, compact a slice or choose a different plan and retry. Group any actual change of authority, public behavior or reserved policy at the task boundary. Approval cannot establish a missing fact.
