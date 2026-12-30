# APV 3 · Adapter evidence

Design draft for [Abide](host.md) and the [foreign write boundary](foreign-examples.md#settling-a-foreign-write). The [worked proof](adapter-evidence-examples.md) checks a six-byte writer's adapter and replays five faulty edits.

**Check what the adapter lets each side observe, including when it asks to read memory.** A late callback can arrive after the original work is gone. If the adapter copies the reply before noticing the stale ticket, it can leave the writer's state unchanged and still violate the boundary.

## The claim

Call the first claim `callback_write 0`. The subject is a complete canonical Apace program and its `run` entry. It implements the decision part of the adapter for one exclusive `write/0` binding, one outstanding operation and the [`progress_0` encoding](foreign-examples.md#settling-a-foreign-write). The [controller](fixtures/adapter-evidence/adapter.apace) is pure. The host owns the protected state and carries out its actions.

For every finite sequence of model events from the open phase, require normal calls, the specified actions in order, and exactly the permitted bytes on each action. Include malformed notifications, unrelated senders, duplicates, callbacks during submission, late wakeups, and attempts to resume or transfer too soon. A write may remain pending indefinitely.

Three arguments meet here.

| Question | Evidence |
|---|---|
| Which range does the writer request and how will it handle a legal reply? | [APV 1](service-evidence.md) on the source, roots and service image. |
| Which bytes does the stream actually accept, and when is it ready? | [APV 2](provider-evidence.md) for the serial queue, or evidence covering the selected provider. |
| Which request and notification can cross the boundary, and what may the host do next? | APV 3 for this controller under the host rules below. |

The controller must check **all** one-through-six-byte offers and every callback shape even if one selected queue accepts at most three bytes. Preserve the exact controller claim across compatible selections. Recheck the connection to each actual host and provider separately.

## What the host supplies

The [host](host.md#one-turn-across-a-wait) validates the APX site, grant, original immutable six-byte head, saved cursor `s` and suffix length `6 − s`. It owns the binding, code and work holds, continuation, quota account, completion place, ticket and watch. It serializes each decision and its publication against competing events. An entry into foreign code can call back immediately after the pending record is visible.

Use three independent equality facts. The first matches the authenticated channel, the second the binding and owner generation, and the third the outstanding operation ID or current watch ID in its own namespace. Obtain them from protected routing state before accessing reply memory. The model sees all eight combinations. This reduction requires that the controller can observe identities only through equality, that lookup survives retirement and that obsolete identities cannot match again.

Establish release of the offered range from the selected provider contract and any required observation. The release bit is a host fact. The wire encoding contains no such flag. A missing guarantee blocks qualification. If a current callback arrives without required release, isolate the operation with its backing and holds intact.

## Calls and actions

Use a private [revision B exchange](bootstrap.md#a-bounded-host-interface) with fourteen input bytes, `used = 14`, and status zero with ten output bytes. Zero every unused input and output position. Only the host constructs calls. These frames are outside APX and the native calling convention.

| Input offsets | Meaning |
|---|---|
| 0, 1 | Private phase code and event number |
| 2 | Cursor 0 through 5 for submit, actual held count 1 through 6 for decode |
| 3, 4, 5 | Channel, binding and identity matches for notice or wake, each 0 or 1 |
| 6 | Release established for this notice, 0 or 1 |
| 7 | For notice, exact length 0 through 5, or 6 for any larger length. For decode, 1 or 5. |
| 8 through 13 | Original head for submit, exactly the authorized bytes for decode, otherwise zeros |

Read the output as successor phase, action, status, count and six byte positions. All status and count fields are zero unless specified. Every unused byte must be zero. Require the following host interpretation.

| Action | Meaning |
|---|---|
| 0 · None | Publish the phase change only. |
| 1 · Send | Require count `6 − s` and exactly the original suffix in the first count positions. Reserve and pin that range, hold that count and install a fresh pending identity before one provider entry. |
| 2 · Inspect | Read exactly count bytes of stable reply memory and invoke the private decoder within this same serialized callback. |
| 3 · Record | Store one [service reply](service-image.md#interpreting-a-return) using status 1 through 4 and its progress count. Convert the hold to confirmed spending once and release the remainder. A denied attempt made no submission. On blocking install a fresh watch and arm with a recheck. |
| 4 · Isolate | Stop ordinary processing. Keep all uncertain work and coverage for reconciliation. |
| 5 · Resume | Give the scheduler one claim on the pinned reply and continuation. |
| 6 · Consume | Consume the current readiness observation exactly once. |
| 7 · Transfer | Permit the prepared owner change, preserving the stream, queue, cursor, quota and any watch or latched observation. |

A match on action 2 is itself observable. A notice carries **no payload**. Only after this action may the host copy the indicated bytes. Keep the original pending identity and count fixed through decode and recording. Release callback memory after synchronous use. A competing callback must see either the old pending operation before this transaction or the completed decision afterward.

## Reference transitions

Start in `open` with private code zero. Phase names describe obligations. The suffix `_wait` means a blocked answer still needs a readiness observation. For each event use the following rule. In every unlisted phase stay put and emit no action. Decode is internal and exists only as the second half of a permitted inspection.

| Event | Rule |
|---|---|
| 0 · Submit | From `open`, send and enter `entering`. |
| 1 · Deny | From `open`, record `denied` without contacting the provider and enter `inline`. Only a known refusal before submission permits this event. |
| 2 · Return | End the start phase. Move `entering` to `pending`, `inline` to `recorded`, or `inline_wait` to `recorded_wait`. Return alone supplies no progress. |
| 3 · Notice | Only `entering` and `pending` with all three matches can act. Require release and length 1 or 5 to inspect. Otherwise a matching pending notice isolates. |
| 4 · Decode | Record a legal answer. From `entering` enter `inline`, from `pending` enter `recorded`. Use the corresponding `_wait` phase for blocked. An illegal answer isolates. |
| 5 · Wake | With all three matches, consume readiness. Remove `_wait` from the current phase or move `parked` to `open`. |
| 6 · Claim | From `recorded` or `recorded_wait`, resume and enter `claimed` or `claimed_wait` respectively. |
| 7 · Commit | A successful host commit moves `claimed` to `open` and `claimed_wait` to `parked`. |
| 8 · Fail | A failed disposition or fault while claimed enters `failed` with work preserved. |
| 9 · Move | Permit transfer only from `open` or `parked`. Preserve the phase. The supervisor must still pause and check live obligations. |
| 10, 11 · Timeout, revoke | No controller change. The host enforces revoked rights on future use. |

Action 4 always enters `isolated`. Both `isolated` and `failed` stop dispatch. Neither can leave through a later ordinary event. The host owns recovery. It also selects commit or fail from the actual computation. A controller decision cannot manufacture a successful commit.

For decode, one byte `01` means blocked and `02` means closed. Each has zero progress. Five bytes must be `00` followed by a little-endian unsigned count from one through the actual offer. Reject high bytes before using the low byte alone. No callback can produce `idle` or `denied`.

## APV 3 on disk

Use [APV canonical lists, digests, IDs and numbers](apv.md#apv-0-on-disk). One file carries one attempt on two ASCII lines, each terminated by LF. The grammar wraps for readability. Braces indicate repetition.

```text
File       = Header LF Attempt LF
Header     = (apv 3 (source Digest) (entry Id) (model callback_write 0))
Attempt    = (evidence 0 (by (simulation 0 (states Code { Code }) (check Phase { Phase }))))
           | (evidence 0 (counterexample (trace 0 (events Event { Event }) (observed Byte { Byte }))))
Event      = (submit Cursor Byte Byte Byte Byte Byte Byte)
           | (report Bit Bit Bit Bit { Byte }) | (wake Bit Bit Bit)
           | (deny) | (return) | (claim) | (commit) | (fail) | (move) | (timeout) | (revoke)
```

Bind the complete canonical source digest, entry and model to the independent request. Use this phase order throughout.

```text
open entering pending inline inline_wait recorded recorded_wait
claimed claimed_wait parked failed isolated
```

The twelve codes must permute 0 through 11, starting with zero. They propose a mapping from the named phases to the implementation's private states. List a nonempty subset of phases to check in strictly increasing order. Require a cursor from 0 through 5 and bits 0 or 1. Limit a trace to sixteen events, a report to six supplied bytes and an observation to exactly nine bytes. Use at most sixteen files of 4,096 bytes each in this experiment. Reject noncanonical encodings, unknown fields, wrong arities and trailing data. A malformed file contributes nothing.

### Checking a simulation

Derive the transition obligations even without evidence. For each proposed phase start the source at its mapped code. Evaluate the actual definitions and invoked contracts with the [source rules](bootstrap-profile.md#types-and-execution). Check the complete output, including action, byte origins, unused fields and exact mapped successor. Derive the reference action independently of the proposal. Keep the same mapping across all steps.

| Partition per phase | Cases |
|---|---:|
| Six submit cursors with all six message positions free | 6 |
| Deny, return, claim, commit, fail, move, timeout and revoke | 8 |
| Notice with eight identity combinations, two release values and seven length classes | 112 |
| Wake with eight identity combinations | 8 |
| **Every phase** | **134** |

For each of `entering` and `pending` add six held counts times sixteen payload classes. For one byte, split into 0, 1, 2 and 3 through 255. For five bytes, use one class for a nonzero tag, three for tag zero and the first nonzero high count byte in wire order, and eight for tag zero with all high bytes zero and low byte 0 through 6 or 7 through 255. Leave other bytes free. Resolve a branch only when its truth is uniform across the row. Distinct free positions can hold equal values.

A phase requires every row. Check all 1,800 rows for a complete simulation. A failed row leaves that phase open. Combine successful phases only under the **same mapping**. Start at zero and use induction on events. Each ordinary step preserves the relation. A matching inspection preserves the pending phase until the immediate decoder step, which must also preserve the relation. This covers arbitrary finite histories without a schedule length limit.

### Checking a failure

Start both machines in their actual initial states. Replay events in order. For `report`, interpret the four bits as the three matches and release. Derive the length from the supplied bytes. Length six represents an oversized report. Pass only metadata to notice. If both sides request the same inspection, construct decode from the actual held count and those bytes. Never accept an injected decoder call or a chosen intermediate phase.

Compare the nine action bytes at each step, carrying each machine's own successor forward. Require agreement through every earlier event. At the last event require the first differing action, including a mistaken inspection request, to match `observed` exactly on the implementation side. A wrong proposed phase map alone cannot refute the controller. This rule handles successful calls returning mismatched actions. Other failures need their own arguments.

Use the [ordinary evidence decisions](apv.md#checking-a-release). One complete relation establishes the claim. A checked action witness refutes it. Contradictory checked answers stop qualification. Otherwise report `unknown` with missing coverage. Unsupported operations, exhausted budgets and failed proof attempts supply no negative verdict.

## Joining the live path

For each deployment bind the actual entry points, frame construction, transport, destination, controller and provider builds, synchronization and lifetime rules. Show that native callbacks provide trustworthy metadata and stable bounded reads, and that the host implements the actions once in the required order. Check the full native length before classifying it. Establish actual use of the pinned suffix and continuation, atomic watch registration and recheck, grant serialization, callback retirement, and storage and phase budgets.

For the [queue example](provider-evidence.md#from-the-queue-to-a-deployment), connect one send to one queue publication, keep the resulting answer stable across peer drains and deliver it under the same pending identity after release. A queue latch must survive until consumption, including a transfer. The controller cannot detect a provider that reports a legal count for the wrong bytes.

[APV 4](host-evidence.md) checks the host's scheduling and accounting decisions with this adapter, queue and writer. The [worked case](host-evidence-examples.md) follows a blocked reply through an early drain, a change of owner and a wakeup.

Keep these deployment arguments and their policy-authorized assumptions with the [service decision](service-releases.md#qualifying-the-writer). Missing native support leaves the use incomplete. A controller proof grants no live authority and makes no guarantee about eventual delivery or recovery after host loss.
