# APV 4 · Checking a handover

Use the [two-place writer](host-examples.md#one-deployed-writer), [three-cell queue](provider-examples.md) and [callback adapter](adapter-evidence-examples.md). The [host proof](host-evidence.md) asks when a replacement can take over. The interesting case is a **blocked writer whose stream already has room**.

## Follow the bytes

Start with `ok=12\n` and `ok=13\n`. Each line has six bytes. Submit the first line and let the queue accept the first three. Pause the writer and try to move it.

| Event | Queue | Committed cursor | Spent | Held | Can the paused owner transfer? |
|---|---|---:|---:|---:|---|
| Start | Empty | 0 | 0 | 6 | No, the operation is pending. |
| Publish, pause, try move | `ok=` | 0 | 0 | 6 | No, the queue still owes a report. |
| Timeout, return | `ok=` | 0 | 0 | 6 | No, neither event settles it. |
| Report, duplicate, try move | `ok=` | 0 | 3 | 0 | No, the reply still needs its original resume. |
| Claim | `ok=` | 0 | 3 | 0 | No, commit is outstanding. |
| Commit | `ok=` | 3 | 3 | 0 | Yes, subject to a live eligibility check. |

At this point try an ineligible replacement. Owner 1 keeps both lines, cursor 3 and the remaining nine quota bytes. Reopen it.

### A wakeup crosses the transfer

1. Submit `12\n`. The queue is full, so publication produces a blocked answer. The peer drains `o` **before the report**. The answer remains blocked.
2. Deliver the report inline. Arming discovers room and latches a wake. An immediate claim does nothing because start has yet to return.
3. Return, claim and commit. The writer parks with cursor 3. Readiness exists, but the scheduler has yet to consume it. Pause and move. Owner 2 inherits the parked head, two unread queue bytes and the latched watch.
4. Try a stale wake and a fresh start. Neither can open the writer. Deliver the current wake, then try a start by the old owner. Only the wake has an effect.
5. Owner 2 offers `12\n`. Only `1` fits. Settle and commit, then drain `k=1`. The next offer is `2\n`.

Here are the [private host calls](host-evidence.md#the-host-call) for the move and current wake. The first nine fields carry the ledger. The input continues with the adapter phase, decision number, requesting generation and arguments. The output ends with the action.

```text
move   1 1 0 0 3 0 3 0 0   9 5 1 1 0
     → 2 0 0 0 3 0 3 0 0   8

wake   2 0 0 0 3 0 3 0 0   9 8 0 1 0
     → 2 0 0 0 3 0 3 0 0   9
```

On the second call every ledger byte stays the same. **The action is the only evidence of consumption in the result.** Ignoring it would let a lost wake pass the test.

### The peer finishes a line before the host

Publish `2\n` and let the peer drain both bytes before the report. The peer now has six bytes. The host has spent four and holds two, with the first head still at cursor 4. The two newly drained bytes still await settlement.

Return, report, claim and commit. The first head is released, six bytes have been spent and the cursor is zero. Finish the second line in two advances of three bytes each. The twelve drained bytes are exactly `ok=12\nok=13\n`. There is no remaining hold.

## Check every reachable decision

The [positive file](fixtures/host-evidence/host.apv) binds the [host source](fixtures/host-evidence/host.apace) and the existing [service](fixtures/service-evidence/writer.apv), [queue](fixtures/provider-evidence/queue.apv) and [adapter](fixtures/adapter-evidence/adapter.apv) subjects.

The [reference traversal](fixtures/host-evidence/closure.awk) reaches 16,660 states. Of 371,924 enabled transitions, 314,808 call the host. Many result in identical calls. For example, several amounts of unread data can accompany the same move request. The host receives no queue bytes. Check the complete successor and queue contents in the model before sharing the host evaluation.

| Decision | Distinct fourteen-byte inputs |
|---|---:|
| Start, commit, pause, reopen, revoke, claim | 3,440 each |
| Report | 2,376 |
| Move | 6,880 |
| Wake | 2,008 |
| **Total** | **31,904** |

Omitting wake leaves 29,896 inputs checked. A file proposing only 2,007 wake inputs adds nothing. A correct second file completes the argument. Repeating the same file cannot increase coverage.

The example lines help read a trace. The traversal uses twelve free byte positions. It checks the origin of each drained and occupied byte, even where the example values happen to match.

## Replay a bad decision

The [driver](fixtures/host-evidence/check.sh) applies each edit to a temporary draft with its own subject. Each one compiles, and all three dependencies remain the same.

| Faulty edit | Changed decisions out of 31,904 | First disagreement in the submitted trace |
|---|---:|---|
| [Charge the hold](fixtures/host-evidence/charge.change) | 560 | [Event 3](fixtures/host-evidence/charge.apv) spends six for the first three bytes. |
| [Allow transfer after settlement](fixtures/host-evidence/early.change) | 41 | [Event 6](fixtures/host-evidence/early.apv) changes the owner with three spent and cursor zero, before resume. |
| [Ignore revocation](fixtures/host-evidence/revoke.change) | 20 | [Event 8](fixtures/host-evidence/revoke.apv) sends the next suffix. The original submitted write was allowed to finish. |
| [Retain a completed head](fixtures/host-evidence/repeat.change) | 48 | [Event 15](fixtures/host-evidence/repeat.apv) resets the cursor without advancing the inbox. The first line would become eligible again. |
| [Ignore the new owner's wake](fixtures/host-evidence/wake.change) | 144 | [Event 16](fixtures/host-evidence/wake.apv) returns action zero instead of nine in the call above. |

Delete the drain from the last trace. The blocked answer now arms a watch on a full open queue. The final wake is unavailable, so that trace cannot refute the draft. Inventing an observed owner or extending a trace past its first disagreement likewise supplies no refutation.

## Run the checks

Run the checks from a trusted checkout with [apace-author built](../apps/author/readme.md#build), OpenSSL and `xxd`. The script compiles and runs the local Apace fixtures.

```sh
sh docs/fixtures/host-evidence/check.sh
```

The driver rechecks APV 1, 2 and 3 first. The [event model](fixtures/host-evidence/model.awk) uses the checked service equations and [source evaluation](fixtures/provider-evidence/source.awk) of the queue and adapter. The [evidence reader](fixtures/host-evidence/evidence.awk) checks the host source on the resulting inputs. The [focused paths](fixtures/host-evidence/examples.awk) include this handover, revocation during a submission and closure with a pending watch.

The [native batch](fixtures/host-evidence/batch.apace) calls the pinned host, adapter and queue entries as private functions. Each of the six builds receives the same 31,904 host frames. The [comparison](fixtures/host-evidence/native.awk) checks the status, published length and every published byte against the reference answers. For each faulty build, it predicts the exact differences in the table above. Each call starts from the reference state so one incorrect decision cannot change later inputs.

Each build also replays the 136 distinct adapter calls and 661 distinct queue calls seen during traversal. These use twelve distinct byte values for the twelve message positions and compare with the source evaluator. The symbolic checks still cover arbitrary messages.

The driver never executes the APX image or code supplied in evidence. The batch exercises pure decisions. It dispatches no real effects and leaves the [native deployment obligations](host-evidence.md#what-remains-with-a-deployment) open.
