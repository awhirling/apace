# Apace 0 · Foreign interfaces and boundary validation

Design draft for [execution environments](environments.md), [effects](effects.md) and the [general compiler](compiler.md). The [worked cases](foreign-examples.md) use a field reader, a tree search and a stream writer.

**Give foreign callers a way to exchange values. Give foreign providers a specific operation to perform.** Keep the choice of library, calling convention and storage in the build. An agent writing a parser should be able to test its entire contract on a machine without the host library.

For example, a caller can supply a slice containing a truncated field. The parser should get to see that slice. If the frame declares six payload bytes but contains only two, there is no such slice to pass to the parser. If a writer later receives an impossible count for a submitted write, discarding the count cannot undo the write. Each case needs a different decision.

## What can cross

| Direction | Binding | What the other side can do |
|---|---|---|
| Call into Apace | One closed, pure export | Supply ordinary arguments and receive an ordinary result or a boundary status. |
| Deliver an event | One deployed inbox route | Attempt admission of one ordinary message under the route's grant. |
| Request external work | One declared [effect slot](effects.md#declaring-a-turn) | Receive the selected request and report its outcome under the bound protocol. |
| Implement a pure operation | One selected lowering of an existing Apace definition | Compute that definition's result under the same obligations as other native code. |

Keep source calls, ownership and the program graph unchanged. There is no bodyless `extern` definition, address-valued expression or general callback into a suspended computation. A [behavior parameter](behavior.md#what-a-provider-promises) still binds checked Apace definitions. A foreign implementation cannot supply a specification, become a proof rule or create an unrecorded call edge.

Use the smallest interface that conveys the meaning. A host can pass an already observed time as an argument. Asking the environment for the time during execution requires a protocol for that observation. The current stream, input and inbox protocols cannot express every library operation. If none fits, define the new operation, authority, replies, possible pending states and observable changes before binding it. A generic “call symbol with bytes” grant would hide these decisions.

## Binding an endpoint

A boundary description belongs to the versioned build and deployment inputs. The issuer selects the public interface and allowed providers. The compiler derives the concrete schema and adapter obligations. The checker reconstructs both independently. For example, this fragment makes [`read_chunk`](type-examples.md#reading-a-length-prefixed-field) callable from a native host.

```lisp
(boundary chunk_v1
  (call @7ce51b4655c344e78502372fc457171f)
  (transport span_0 apace_chunk_v1)
  (encoding values_0)
  (input (bytes 14) (nodes 8) (depth 2))
  (output (bytes 17) (nodes 9) (depth 4)))
```

Here `chunk_v1` names the versioned interface and `apace_chunk_v1` its external symbol on this target. Limits are inclusive. Input limits define the supported representation window. Output limits are obligations on the implementation for every admitted input. Derive both from the required workload or check them against it. An agent cannot make a build pass by shrinking the accepted workload.

- Resolve a call by [closed reference](generics.md#from-source-to-concrete-code), including concrete type arguments and behavior bindings. Pin the export, ordered signature, reachable nominal shapes and contract. Derive the encoding from that signature. Give each separately callable specialization its own endpoint.
- Resolve an inbox by deployed instance, route, concrete message shape and admission protocol. Resolve an effect by selected root, forwarding path, slot position, protocol version and declared limit. The [host](environments.md#resolving-a-build) binds live resources separately.
- Pin the transport, target conventions, adapter and provider implementations, transitive dependencies, limits, supported concurrency, storage lifetimes, failure rules and remaining trust. Check symbols and imports against that selection. Reject missing, ambiguous or incompatible bindings. Verify the actual loaded selection before use.

Select the endpoint and version **before** decoding. Use a distinct symbol, a bound channel or an independently validated outer envelope. A frame cannot select its own schema, caller identity, grant, resume function or destination. An ID or export in a checkout creates no listener. Keep unselected functions and private entry points inaccessible through the adapter.

## A first value encoding

`values_0` is a portable encoding for bounded interchange. The endpoint supplies the schema and the exact frame extent in bytes. Encode input arguments in order with no surrounding tuple. Encode one result or one message. No embedded type IDs, addresses, padding, terminators, alignment gaps or trailing data.

| Value | Bytes in order |
|---|---|
| Unsigned or signed word | Declared width, little endian. Signed words use two's complement. |
| `bool` | One byte, `00` or `01`. |
| Pair or record | Components in order. For records use declaration order. |
| Fixed array | Exactly its declared number of elements, no length field. |
| Slice | A `u32` element count followed by exactly those elements. |
| Option | One byte, `00` for absent or `01` followed by the present value. |
| Declared variant | A `u32` zero-based arm index followed by just that arm's payload, if any. Require every arm index representable. |
| Inductive value | Encode the variant as above. Expand each child inline in its position, including repeated occurrences of a shared child. |

Use the instantiated [ordinary types](types.md#which-types-exist). Reject unsupported shapes when resolving the endpoint, even under an unused arm. Keep protocol-specific reply and status types in their protocol adapters in this profile. A user variant with similar fields never settles an operation. Owners, views, mathematical integers, code references and capabilities have no encoding here.

One **node** is one occurrence of a typed value. Count the aggregate itself and its active children. A scalar, an empty array and `none` each cost one node. A length or tag prefix adds no node. Each argument starts at depth one. Descending into a component, element or payload adds one. The depth of no arguments is zero. Sum nodes and bytes across arguments and take the maximum depth. The value of a zero-byte element still costs a node.

### Decoding arbitrary bytes

Use a stable frame, a cursor, a remaining node allowance and a bounded stack of pending components. Process in declaration and element order. Keep the first error under the following rules.

1. Check the outer extent against the byte limit before reading. Exceeding any declared input limit gives `outside_window`. This says nothing about the validity of the rest of the frame.
2. Before entering a value check depth and charge a node. Read only the bytes needed for the next scalar, tag or length. With extent `L` and cursor `p` require `p ≤ L` and `width ≤ L − p` before advancing. Missing bytes, a noncanonical boolean or an unknown tag give `bad_frame`.
3. After selecting a constructor or reading a count, check that its immediate children alone fit the remaining node allowance before iterating. For an array use its declared count. Check each child again on entry as descendants use the allowance. Never allocate from a count alone. Check every stride, product, offset and target conversion before use. A zero count requires no child access.
4. Require exact exhaustion after the last argument. Leftover bytes give `bad_frame`. Only then can the adapter expose the decoded arguments to the next stage.

A finite limit on bytes alone cannot bound a slice of empty arrays. Conversely, a small native graph can expand into a large frame. Count occurrences before sharing or compression. Bound partial decoding, scratch, cleanup and rejection paths in the [resource plan](resources.md#combining-costs). Derive faster checks only if they preserve the specified decision, including which error comes first.

For a fixed schema, every value inside the limits must survive encoding and decoding unchanged. Every successfully decoded frame must re-encode byte for byte. Establish the two directions by the scalar rules, ordered components, tag cases and [structural induction](recursion.md#height-and-induction). Also prove termination and bounded access on **rejected** frames. Round trips through two implementations with the same bug can still agree.

## Calling a pure export

The first native transport, `span_0`, uses a fixed, nonvariadic target calling convention. The following is a logical prototype. Generate the actual declaration and adapter for the selected target.

```text
u64 apace_chunk_v1(readonly_byte_pointer input, u32 length,
                   writable_byte_pointer output, u32 capacity)
```

The host supplies readable initialized input and exclusive writable output for the indicated byte ranges. Require disjoint backing ranges, including aliases through other mappings. Keep input stable and both ranges live until return. A null pointer is permitted only at zero extent. Never dereference or form a derived address for an empty range. Neither address escapes. Keep adapter scratch separate.

These are obligations of a trusted native caller. A plausible pointer and length cannot establish that memory belongs to the caller or will stay mapped. A host accepting arbitrary senders must supply an enforced boundary, for example an owned message or checked offsets into a host-controlled region. For an offset `p` and count `n` in a region of size `L`, first check `p ≤ L` and `n ≤ L − p` in bytes. Establish access, lifetime, synchronization and separation there before forming native addresses. Acquire a coherent snapshot under the host's rules or hold an immutable lease through the last read. Checking one copy and executing on mutable original bytes is invalid.

The unsigned return word has the status in its high 32 bits and a byte count in its low 32 bits. Both frame limits must fit `u32`. First establish availability, then apply the ordered decoding rules. Use the following statuses.

| Code | Status | Count and consequence |
|---|---|---|
| 5 | `unavailable` | Zero. The host could not admit the call or reserve its private workspace. |
| 1 | `bad_frame` | Zero. Decoding failed under the ordered rules above. |
| 2 | `outside_window` | Zero. A representation limit or additional declared input window excluded this input. |
| 3 | `outside_domain` | Zero. The decoded arguments failed the export's `require`. No body ran. |
| 4 | `short_output` | Exact encoded result size. The pure computation succeeded but the destination is too small. |
| 0 | `returned` | Exact size of the published result, possibly zero. |

Reserve for the full supported result independently of caller capacity. After decoding, check any additional deployment predicate, then establish `require` before using code specialized to it. Evaluate the export once, establish its guarantee and size the result privately before comparing with capacity. A call with zero capacity can therefore discover the required size. Repeating a call runs it again. This convention applies only to pure calls.

Publish precisely the initialized result prefix on `returned`. Leave the suffix and, on every other returned status, the whole destination unchanged. Staging is the baseline. Direct construction needs proof that no subsequent failure can expose a partial result. Keep the caller from observing intermediate stores. A transport that can fail midway through publication needs separate framing and completion rules.

A source fault, including a failed guarantee, takes the diagnostic path (code 6, zero count). A broken output bound or detected provider failure takes the host failure path (code 7, zero count). Both preempt normal publication. A caller violating native memory obligations, a crash or loss of the transport may yield no trustworthy return at all. Discard unpublished output. None of these conditions can produce a source `none`, a shorter slice or a successful empty return.

## Events and external operations

An event source and a completion source have different rights. A timer delivering a new event must obtain inbox admission. A stream completing an existing write can settle only that operation. Neither can supply service state or call a resume address.

### Inbound messages

Bind the sender to a specific [inbox route](concurrency.md#messages-and-capacity). Check the channel's authority before spending the route's decoding budget. Validate one stable message with the bound schema and input window. Report `bad_frame` or `outside_window` under the same decoding rules. Check the route predicate before admission. A false predicate gives `outside_window`. Prove that the route and service invariants together establish the turn requirements when the message reaches the head. A malformed envelope is an ingress failure and makes no admission attempt. A valid byte slice containing malformed application data can still be a valid message for an Apace parser.

Copy into owned storage or transfer a checked lifetime covering queuing, saved state, pending operations and any later use. At the atomic admission decision recheck the grant and generation, then the open state and occupancy in the usual order. Publish one complete envelope and work ID on `enqueued`. Preserve `denied`, `closed` and `full` exactly. Never report `full` for a decoder failure. Budget decoding attempts separately from accepted work.

A foreign callback can deliver a message during another turn. It cannot enter the running instance. Delivery and commit remain scheduler actions. If the sender loses an acknowledgement, admission may already have happened. Repeating a post creates new work. Reliable deduplication across retries would require a protocol with its own request identity, retention and recovery rules.

### Outbound requests and completions

Use [prepare, submit, wait and settle](effects.md#dispatch-and-settlement). Keep native details in an adapter for the specific protocol. Normalize a request before translating it. For a write expose just the offered bytes to the provider. A provider that may retain them until completion needs stable backing through confirmed release. Do not expose the rest of an allocation to a provider entitled only to a slice.

1. Reserve the operation, completion place, saved state and [quota coverage](resources.md#reservations-and-quotas). Register a fresh pending identity tied to the provider, binding, generation, request, snapshot and resume before a completion can arrive. Serialize authorization and submission. Avoid holding a lock across the provider call if an inline callback would need it. Only a known refusal before submission can yield `denied`.
2. A callback delivers a notification to the host. Establish its origin from the bound channel. Match the outstanding identity independently of the payload. Ignore unrelated, stale and duplicate notifications. Avoid identity reuse while an old notification could still match.
3. Validate a matching answer against both the protocol and the **actual request**. Serialize validation and settlement with competing notifications. A valid reply claims the pending operation once. Record progress and any release, settle the quota and mark the pinned resume for scheduling. An inline callback records the event and returns immediately. Only the [scheduler](concurrency.md#the-reference-scheduler) can run the resume, after the current phase releases its claim.
4. An impossible answer from the responsible provider stops affected dispatch and removes the operation from normal completion handling. Keep uncertain progress, storage and holds for reconciliation. A timeout or lost callback also supplies no progress fact. Never invent zero progress, resubmit the operation or resume with unchecked fields. A valid settlement followed by a resume fault retains the recorded external change.

Keep callback context alive independently of the work item until the provider can no longer refer to it. Alternatively use a host lookup that remains safe after retirement, as in the [ticket example](foreign-examples.md#settling-a-foreign-write). A completion that certifies progress but permits continued buffer access needs a separate release guarantee and reservation. The first write adapter requires release at settlement. [Handover](concurrency.md#cancellation-and-upgrades) waits for settlement and commit, transfers outstanding duties and invalidates old bindings.

## Native providers and trust

Describe each native import by its exact library or provider selection, symbol, calling convention, ordered native types, return representation and error mapping. Include signedness, widths, valid ranges, any layout and alignment, nullability, initialization, aliasing, retention, release, threading and callback rules. Include startup, shutdown and dependent imports. A matching symbol spelling establishes none of these facts.

Generate adapters from supported descriptions. Begin with fixed signatures, fixed-width integers and bounded byte ranges. Translate native errors before narrowing counts. Read only fields promised initialized on that outcome. Check an actual count against the requested extent before publishing bytes. Contain foreign exceptions and nonlocal exits on the provider side. Reject an unsupported calling convention or failure model. Keep target-specific shims outside the source type system.

A native optimization of a pure definition needs evidence for the **actual reference computation**, including termination, determinism, output, permitted memory access and lack of external observations or effects. Follow the selected build's fault obligations. Matching an underdetermined postcondition is insufficient. Keep the Apace body available for evaluation and fallback at build time. Never try a second implementation after an uncertain external action. A library with hidden mutable state, callbacks or failure that can affect the answer needs an explicit model covering them or a different interface.

Separate three claims.

- **Representation.** The checked adapter maps bytes and native fields to the intended values and back without violating storage or lifetime rules.
- **Meaning.** The provider performs the promised action and reports the truth. A legal count alone cannot establish which bytes a stream actually accepted.
- **Confinement.** The provider can reach only the resources the deployment allows. An ordinary call into native code sharing the process relies on that code honoring its obligations. Where that trust is unacceptable, require enforced separation with mediated communication or reject the plan.

Record precisely what is proved, enforced or assumed and who authorized each assumption. Isolation cannot make a false answer true. A source-level effect declaration cannot restrict arbitrary native instructions. An unqualified implementation has no automatic right to join the trusted runtime.

## Evidence and evolution

Derive [claims](verification.md#deriving-the-required-claims) from the selected roots and actual dependencies. Reconstruct the public schema, allowed imports, layout translations, decoding bounds, error precedence, publication and callback transitions. Check that the supported window covers the issued cases, including failures. The envelope checks must work even when the source precondition is false. Reject circular reasoning that uses `require` to justify the reads needed to decide it. Account for rejected traffic, copies, retained backing, concurrent callers, deferred cleanup and old generations. A nonreentrant provider needs serialization or separate instances. Include any resulting waits in progress claims.

Use model providers for offline replay. Compare the value and interaction trace at the Apace boundary and the bytes, statuses and ownership events at the foreign boundary. Require native evidence for the actual adapter and provider selection. Missing evidence leaves a required claim `unknown`. Return the endpoint, direction, component path, offset or operation, expected condition and a minimal reproducible witness when available. Keep live credentials and private traffic out of reusable fixtures.

Preserve an existing external binding under its issued rules. By default keep the exact accepted frames, decoded meanings, failure distinctions, response bytes, authority, lifetime promises and visible histories for the same inputs and host choices. A weaker source preservation rule does not relax an existing wire promise. Give incompatible encodings or transports a fresh versioned binding. If the source signature also changes, follow [interface evolution](changes.md#interface-evolution). Retain old adapters for their clients and pinned work until retirement is authorized.

An agent can regenerate a wrapper or remove a copy within the issued policy when the same obligations still hold. Recheck the affected lifetimes, native evidence and budgets. Reuse independent source claims. A new trust assumption, grant or public behavior needs authority at the task or deployment boundary. Group related decisions there.

Start with `values_0` and pure `span_0` calls, then inbox ingress and one write provider. Implement maintained generators and conformance cases in Apace. Keep the [revision B exchange](bootstrap.md#a-bounded-host-interface) and private native layouts unchanged. General native struct exchange, variadic calls, arbitrary function pointers, shared mutable foreign objects and cross-process crash recovery remain outside this first profile.
