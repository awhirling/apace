# Should the writer retry after a crash?

**The saved cursor alone cannot answer this.** This experiment takes the [APV 4 writer](host-evidence-examples.md) past its running-host assumption. The [current queue](providers.md#decisions-and-changes) promises no recovery across a crash. The second half asks what a stronger provider would have to promise.

## Two histories, one surviving record

The writer has committed `ok=` from the first line, `ok=12\n`. It offers the remaining `12\n` and returns from submission. Save the owner, work, binding, selected code, message and operation identity along with the following state.

```text
first head   cursor 3   spent 3   held 3   pending   no reply
```

Consider two schedules on the three-cell queue. In both, the peer drains everything available, the host stops before receiving a report and the provider loses its volatile state. The peer's history is invisible to the restarted host.

| History | Before the crash | Peer has seen |
|---|---|---|
| A | The original three bytes drain. The second offer has yet to publish. | `ok=` |
| B | One cell opens before the second offer publishes. The queue accepts `1`. The peer drains the rest. | `ok=1` |

The saved record is byte-for-byte identical. Both queues restart empty. Suppose the old sender can no longer act and the same destination remains available.

| Decision | A | B |
|---|---|---|
| Send `12\n` again | `ok=12\n` | `ok=112\n` |
| Assume one byte succeeded and send `2\n` | `ok=2\n` | `ok=12\n` |

Reusing the original operation ID cannot prevent a duplicate if the provider has forgotten it. An empty queue tells us nothing about bytes already drained. To preserve the stream with the current guarantees, **stop and retain the work, hold and uncertainty for reconciliation**. A timeout cannot settle the offer.

## What a durable provider could change

Assume a hypothetical provider can recover its complete history for the operation. First prevent any old worker or in-flight submission from acting outside the recovery decision. Preserve the same exclusive destination and recheck authority. Ask about the original operation ID and exact request.

- **Applied.** Recover the original reply and establish release. In B, record one byte, spend one from the hold and return the unused two. Run the pinned resume and commit. The next operation has a fresh ID and offers `2\n`.
- **Definitely never applied.** In A, finish the original attempt under its original ID. A repeat with identical arguments returns its recorded outcome without another write. Reject reuse with a different request.
- **Unknown.** Stop. An expired receipt, incomplete history, identity mismatch, missing release or sender that might still act cannot justify either decision.

The important assumption is **atomic publication with the outcome** at the [actual acceptance point](providers.md#establishing-the-stream-claim). Persisting a receipt after exposing bytes leaves a window for duplication. Recording success before publication leaves a window for omission. The host and provider would need separate guarantees.

| Boundary | Facts that must survive together |
|---|---|
| Host intent, before dispatch | Fresh operation ID, original owner and binding, exact work and suffix, pinned code and saved cursor, pending phase and quota hold. |
| Provider publication | Accepted prefix and resulting destination state, operation ID bound to the request, original outcome and protection against duplicate publication. Preserve or independently establish release before settlement. |
| Host settlement | Match the operation once. Save the reply, convert the hold to confirmed spending and mark the completion ready for the pinned resume. |
| Host commit | Publish the next cursor and inbox position with consumption of the completion. Preserve operation identity long enough to reject old work. |

These are separate transitions. A durable outcome connects them. After a crash with a recorded answer, finish the pure resume and commit without a second charge. After a committed transition, a surviving old receipt cannot trigger another completion. Retire receipts only when an earlier checkpoint or delayed request can no longer make them relevant.

## Run the experiment

From the repository root with [apace-author built](../apps/author/readme.md#build) and OpenSSL, run the following.

```sh
sh docs/fixtures/recovery/check.sh
```

The [fixture](fixtures/recovery/restart.awk) reuses the [APV 4 transitions](fixtures/host-evidence/model.awk), including source evaluation of the host, adapter and queue. On each of the two lines it hides zero, one, two or three bytes of progress. For every history it tries all four next offsets. Of 32 guesses, eight are correct, twelve duplicate bytes and twelve omit bytes.

The hypothetical lookup resolves eight pending cases. For each of the six published outcomes, also restart after settlement and after commit. All **20 recovery cases** must finish the affected line once, charge exactly six bytes for it and leave no hold. The checker observes byte origins separately from the recovery decision.

These are simulated restarts with a fully drained queue. The experiment assumes intact host checkpoints, stable message and code identities and a single recovery owner. It exercises no disk, native provider or live stream. It leaves unread data, blocked operations, concurrent replacements, repeated crashes and end-to-end delivery open.


## Try automatic recovery on a local file

The [native recovery example](../verification/recovery/readme.md) keeps the destination bytes and the exact receipt in one file. An interrupted writer can finish the original operation after checking that file against its saved intent. Its tests stop the process on both sides of each rename and repeat recovery after another interruption. This guarantee applies to the example's local destination. The volatile queue above still has no durable record of acceptance.
