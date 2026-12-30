# APV 4 · Host evidence

Design draft for the [Abide host](host.md). The [worked proof](host-evidence-examples.md) follows a writer through a change of owner while its queue has a wakeup waiting.

**The queue can be ahead of the quota, and the quota can be ahead of the cursor.** A peer can drain three bytes before the provider reports them. The host can then charge those bytes before the writer commits. Switching owners at either point risks sending the same prefix twice.

## The claim

Call the first claim `writer_handover 0`. Check a [host decision function](fixtures/host-evidence/host.apace) for one deployment, from the first accepted work through any finite sequence of events. Require normal calls and exactly the specified actions and host state. Require the stream to be a prefix of the two original messages, with each byte accounted for once, in order. A stopped or indefinitely waiting writer can satisfy this safety claim.

Use two immutable six-byte messages already admitted in FIFO order. Leave all twelve bytes arbitrary. Close further ingress. Give owner 1 one exclusive `write/0` binding, a six-byte request limit and a twelve-byte confirmed quota. Allow one transfer to owner 2 with the same image, destination and state meaning. The generations can refer to different [build selections](service-release-examples.md#choose-the-request). Their authority and actual identity are separate inputs to admission.

Require complete independent derivations for these exact subjects before relying on the composition.

| Component | What the host may rely on |
|---|---|
| [APV 1](service-evidence.md) · `prefix_x86_64 0` | The selected turn offers the entire suffix at site 0 and saves the cursor. The bound resume and commit implement the checked result and disposition for every legal reply. |
| [APV 2](provider-evidence.md) · `queue_write 0` | Acceptance at publication in the three-cell queue, the corresponding wire reply, and the drain, closure and readiness rules. |
| [APV 3](adapter-evidence.md) · `callback_write 0` | The exact suffix, bounded inspection, reply decoding, ordering of start and resume, and the permission to consume a wake or change owners. Use phase codes 0 through 11 in reference order. |

Use the equations justified by those claims. The checker must still show that each component receives **the right input at the right time**. A collection of individually successful proofs cannot rule out charging the requested count instead of the reported one.

## What the model supplies

Serialize the following events. A decision and publication of its actions form one step. A provider call can span many steps. Keep its operation, work, binding, image, backing, saved value and reply pinned as required by the [host interface](host.md#one-turn-across-a-wait). The model supplies separate completion storage, fresh identities, authenticated equality tests, release at publication, and an atomic arm with recheck. A queue command is the only way to change the destination.

Start with an open adapter, empty queue, no watch, no pending work at the provider and zero completed messages, cursor, charges and holds. Owner 1 is running with its grant. Apply the following rules. An ineligible supervisor or worker request has no effect. An event requiring a particular external occurrence, such as a current wake, is available only when that occurrence is possible.

| Event | Transition |
|---|---|
| `start` | Require open, running and an unfinished head. Invoke the turn on the committed state. If revoked, record denied through the adapter without sending. Otherwise reserve the full suffix and pin one pending operation before issuing exactly the adapter's send. |
| `publish` | Require an outstanding, unpublished offer. Run the queue write once. Publish the state, release backing for provider access and freeze the answer until settlement. |
| `return` | End a live start phase. This may precede or follow publication or a report. An inline record becomes available to the scheduler. |
| `report` | Require the frozen answer. Deliver a matching, released notice. Inspect exactly the authorized bytes and decode against the hold. Record once, spend the actual progress and clear the entire hold. On blocked, arm immediately and recheck. |
| `claim` | Only a recorded answer after return permits the scheduler to claim one resume. Use the saved cursor and actual recorded reply. A wait gates starting again, never this resume. |
| `commit` | Require a claim. Commit the actual result against the old cursor. Publish the returned cursor, remove one head only on complete and clear the completion. On failure preserve the unfinished work and stop. Follow the adapter's commit or fail transition. |
| `drain`, `close` | Run the respective peer command, including when a report is delayed. Keep any existing answer unchanged. |
| `wake` | Require a latched watch. Deliver the current observation to the adapter and consume it in the queue. This can happen before return, before commit, while parked or after transfer. |
| `pause`, `reopen` | Stop new starts or permit them again. An admitted operation still finishes through commit. Reopening cannot restore revoked rights. |
| `move`, `unfit` | Try a qualified replacement or a failed eligibility check. Require the first owner, a pause, live grant, eligibility and adapter transfer permission from open or parked. Atomically change the generation, reopen and preserve all obligations, including the watch. |
| `revoke`, `timeout` | Revocation prevents future submissions and transfers. Neither event undoes an accepted submission. Timeout changes no state. |
| `stale_report`, `stale_wake`, `duplicate` | Deliver a notification with an obsolete ticket or repeat a provider callback while its reply is recorded or claimed. Expect no inspection, settlement or consumption. |

For `start`, `claim`, `commit`, `pause`, `reopen`, `move`, `unfit` and `revoke`, also try the other generation with the event prefix `other_`. It has no authority to act. APV 3 separately checks every combination of notification identities. Here a stale notice and an ignored duplicate both produce the same absent record for the host. A matching malformed callback cannot arise from this queue. Its isolation is covered at the [adapter boundary](adapter-evidence.md#reference-transitions).

## The host call

Use a private [revision B exchange](bootstrap.md#a-bounded-host-interface). Pass fourteen bytes with `used = 14`. The result must have status zero and ten published bytes. Keep these frames inside the model. Neither a service nor a sender can choose them.

| Input offsets | Meaning |
|---|---|
| 0–2 | Owner 1 or 2, paused bit, revoked bit |
| 3–4 | Completed heads 0 through 2, committed cursor 0 through 5 |
| 5–6 | Held and spent bytes |
| 7–8 | Recorded status and progress. Zero both with no completion. |
| 9 | Adapter phase before this event |
| 10 | Decision number in the table below |
| 11 | Requesting generation, zero for report or wake |
| 12–13 | Event arguments below. Zero all unused positions. |

The first nine result bytes are the complete successor of fields 0 through 8. The last is an action. Action 0 carries only field updates, including a pause or revocation. Compare the full published prefix even when no action is allowed.

| Decision | Arguments | Permitted action when enabled |
|---|---|---|
| 0 · start | — | 1 submit, 2 deny |
| 1 · report | Adapter record status and count, or zeros for no record | 3 settle, 4 settle and arm |
| 2 · commit | Checked next cursor and disposition on an authorized claim | 6 commit, 7 fail |
| 3 · pause | — | 0 |
| 4 · reopen | — | 0 |
| 5 · move | Eligibility bit | 8 transfer |
| 6 · revoke | — | 0 |
| 7 · claim | — | 5 resume |
| 8 · wake | Adapter consume permission bit | 9 consume |

Use the [service status and disposition codes](service-image.md#interpreting-a-return). The host receives the record or consume decision from the adapter. The model checks them against the actual queue and matching identity before supplying the arguments. For commit provide the service's checked output only after an authorized resume. Publication, peer commands, return and timeout advance the surrounding model without a host decision call.

## Deriving the closure

Start at the issued initial state. For every state try every enabled event, including attempts that leave the state unchanged. Compute successors from the required behavior, independently of the proposed host. Keep each new state for further exploration. Include the nine host fields, adapter phase, all seven physical queue bytes, number drained and the exact unpublished offer or published answer, if any.

Represent each input byte by its original position. The checked components can only copy these bytes. Distinct positions can hold equal values. Require the following invariants, writing `C` for six times the completed heads plus the committed cursor, `p` for recorded progress and `u` for advanced bytes published but awaiting a report.

- `spent = C + p`. During an outstanding submission hold exactly the suffix length. Otherwise hold zero. Require `spent + held ≤ 12` and `u ≤ held`.
- `drained + occupied = spent + u`. Verify the drained origins in order and every occupied position in dequeue order. All are the corresponding positions in the concatenated original heads.
- Before publication retain the exact suffix. After publication retain the exact answer. Never have both. The recorded completion survives through the claim and clears only at commit.
- Blocking creates a watch due. After settlement it is armed while full and open, or latched on space or closure. Preserve it through a transfer until consumption.

A complete traversal reaches a fixed point. Deduplicate identical host frames only after checking that their required results agree. For each covered decision evaluate the actual host source and invoked contracts on every distinct frame. Check all ten published bytes. An induction now covers arbitrarily long finite histories. Each actual edge agrees with the required edge, so its successor remains in the checked set. The argument needs no cutoff on the number of timeouts or pauses.

## APV 4 on disk

Use the [APV canonical conventions](apv.md#apv-0-on-disk). One file contains two ASCII records terminated by LF. Braces mean repetition. The display wraps long lines.

```text
File     = Header LF Attempt LF
Header   = (apv 4 (host Digest Id) (service Digest Digest Id Id)
            (provider Digest Id) (adapter Digest Id) (model writer_handover 0))
Attempt  = (evidence 0 (by (closure 0 (states Count) (cases Case { Case }))))
         | (evidence 0 (counterexample (trace 0 (events Event { Event })
            (observed Byte Byte Byte Byte Byte Byte Byte Byte Byte Byte))))
Case     = (Decision Count)
```

Bind the canonical host, provider and adapter sources and their entry IDs. The service fields identify the canonical source, raw image, turn and commit respectively. Match the entire header against the independent selection. Each event is a name from the transition rules. Use the decision names in table order, each at most once per file. Counts are canonical positive decimals of up to five digits.

A closure attempt proposes the state count and the number of distinct frames per named decision. Recompute both. A wrong state count leaves the whole attempt open. A wrong decision count or unsuccessful call leaves that decision open. Combine complete decisions across matching files. The counts cannot limit exploration or establish a result by themselves.

For a counterexample replay one through 64 events from the initial state. Require each event to be available. Reconstruct all intermediate calls and prior results. At the last event require the **first** disagreement with the host, with exactly the ten submitted bytes returned. An invented answer, earlier disagreement or unsupported evaluation supplies no refutation.

Allow up to sixteen files of 4,096 bytes each. Reject malformed files, duplicate or unordered cases, noncanonical fields and trailing bytes. The fixture bounds the graph at 20,000 states with 26 events each, 40,000 distinct host requests and 1,024 expression visits per source call. Exhaustion leaves coverage incomplete. Apply the [ordinary APV decisions](apv.md#checking-a-release) to missing evidence, refutations and contradictory checked claims.

## What remains with a deployment

The argument covers a pure scheduler and accounting function under the serialized event model. A native host still has to implement that serialization, issue each authorized action once, provide stable callback memory, protect routing and lifetime, enforce reservations and verify every live right. Establish the actual build connections, isolation and storage limits for both generations. A transfer to different code or a different destination needs its own argument. Recovery after host loss, eventual delivery and admission authority remain separate questions.

The [restart experiment](recovery-examples.md) shows two histories that leave the host with the same saved cursor and different obligations to the peer. It explores a stronger provider agreement separately from APV 4.
