# Apace 0 · Providers on Abide

Design draft for the [host](host.md) and [service releases](service-releases.md). The [worked provider](provider-examples.md) is an exclusive stream backed by a three-byte queue. [Provider evidence](provider-evidence.md) checks the queue's behavior for arbitrary byte values.

**A provider is responsible for the change a reply describes.** The writer offers `ok=12\n`. The host can check that three is a legal count. If the destination actually received `ok!`, the writer will still resume at three. Establishing that the destination accepted `ok=` requires evidence about the provider.

Start with one outbound [`write/0` slot](effects.md#stream-output). The adapter translates requests and reports. The provider implements the stream, possibly by calling other components. Evaluate the whole path up to the boundary where acceptance takes place. A host can implement both roles internally.

## Three things to identify

| Subject | Who fixes it | Example |
|---|---|---|
| Requirement | Operator issuing the [use](service-releases.md#issuing-a-use), constrained by the checked service | Slot 0 offers one through six bytes to the reply stream of this instance's client. |
| Implementation | Deployment selecting a particular adapter, provider, configuration and dependencies | A serial adapter copies a prefix into a private queue. A peer can drain the queue. |
| Binding | Host admitting this instance under current authority | This queue, its exclusive writer, provider channel, owner and binding generations and shared quota account. |

A requirement must say **where the action counts**. Enqueuing a byte can satisfy local stream acceptance. A use requiring durable storage or consumption by a peer needs a corresponding observation and protocol. Never move the boundary to an earlier buffer to make a check succeed.

Keep the first two descriptions immutable and available for replay. Give the selection a local identity covering the complete description and the exact objects it references. Keep evidence and decisions separately so support can change. Record the provider in the build that incorporates it. For a separately supplied Abide provider the selection belongs to the deployment. The APX site, APB 1, APV 1 and signed service release keep their existing meanings. Live handles, credentials and balances stay with the host.

## Matching a provider

Derive the obligations from the service plan, every declared slot and the operator's use before reading a candidate's promises. Check the following in both the requirement and the proposed implementation.

| Question | What to compare |
|---|---|
| What reaches it? | Root and forwarding path, position, protocol revision, supported requests, limits, normalization, target and [native representation](foreign.md#binding-an-endpoint). |
| What can it do? | Destination and aliases, allowed effects, concurrent users, ordering, acceptance point, possible replies, pending states, readiness, failure and shutdown. |
| What does it retain? | Code, data and callback lifetimes, release signal, outstanding calls and watches, phase costs and storage under maximum overlap. |
| What does it rely on? | Exact adapter and implementation bytes, configuration, imports, platform, isolation, lower providers and assumptions left to the environment. |

Support **every required request**. Allow **only permitted histories**, including repeated calls and adverse timing. Satisfy any additional progress obligations separately. A provider may accept at most three bytes per attempt if it can take a six-byte request and report a short write. A provider whose largest legal request is three fails this slot. A provider supporting larger requests still receives at most six. Keep the [service proof](service-evidence.md#the-claim) over all legal replies even when one provider produces fewer.

Follow each dependency under the actual configuration. Include background workers, other output paths and shared pools. Check their combined demands against [reservations](resources.md#reservations-and-quotas). Stop at a checked implementation, an enforced boundary or an explicit environmental premise allowed by the issued policy. Record the responsible authority, scope, justification and conditions for continued reliance. If the use requires proof, a declaration of trust cannot discharge it. A cycle of promises supplies no evidence. A provider's own rights never become additional service slots.

## Establishing the stream claim

Check against two histories. One records normalized submissions and the host's settlements. The other records actual acceptance at the selected destination independently of the reports. Use mathematical sequences for the argument. A running provider need not retain a transcript.

Let `F` be the concatenation of the prefixes the host has confirmed on this exclusive stream. Let `A` be the bytes actually accepted since the same starting boundary. Account for any preexisting contents separately. For a fresh empty stream both sequences start empty.

- With no submission outstanding, require `A = F`.
- While the single offer `B` is outstanding, require `A = F ++ B[0:k]` for some `0 ≤ k ≤ length(B)`. The accepted part can only grow. The host may have no observation of `k`.
- On settlement require the reported progress to equal the final `k`. Append those bytes to `F` exactly once. No further effect of this submission may reach the stream. For `blocked` or `closed` require `k = 0`. A known host refusal before submission leaves both sequences unchanged.

This identifies the bytes, their destination and their order even if a peer drains them before the callback. The [service argument](service-evidence.md#from-one-turn-to-a-stream) relates `F` to the admitted messages and the cursor. Combining the arguments accounts for the interval when the stream has changed but the host still holds quota, and the later interval when the host has settled but the cursor has yet to change.

To establish the claim, relate the concrete initial state to these sequences. Check every reachable transition, including peer actions, delayed reports, closure and transfer. Show which bytes change at each step, what the adapter reports and which rights and storage survive. Supply separate arguments for [representation, meaning and confinement](foreign.md#native-providers-and-trust). A legal callback encoding, successful test run or authentic build statement alone cannot establish the stream claim.

## Binding and dispatch

1. **Prepare.** Resolve the actual loaded implementation and dependencies. Match them to the qualified selection. Establish the destination from the authorized client route. Resolve aliases to the underlying resource and its lifetime. Two handles to one stream compete for the same exclusive right. Require control over other writers or an authorized premise covering them. If identity or exclusion cannot be established, leave the stream unbound.
2. **Admit.** Recheck the decision, actual resource, channel, grants, account and reservations together. Publish the exclusive claim with the instance and binding generation. Allocate a distinct operation identity for each submission and a distinct watch identity for each wait. A provider label or ticket conveyed in a payload cannot establish origin.
3. **Submit.** Pin the binding, code and normalized offer. Reserve completion space and hold quota for the entire offer. Register the pending identity before entering the provider. Serialize the last authority check with submission. Expose only the selected range. The first adapter must return control within the start budget even if the outcome comes later.
4. **Report.** The first profile requires release of the offered range before reporting completion. Use the [foreign completion rules](foreign.md#outbound-requests-and-completions). Ignore unrelated, stale and duplicate notifications before decoding. Only the host can issue `denied`, and only before submission. Validate the matching reply against the actual offer and settle once. Only the scheduler can run the pinned resume after the start phase yields. Keep callback routing safe through the last possible reference.
5. **Wait after blocking.** Register a fresh watch and recheck the condition as one ordered operation relative to changes in readiness. Remember an observation until the host consumes it, even across commit or handover. Closure must also wake a parked writer so it can learn `closed` on its next authorized attempt. A wake permits a new check. It cannot supply a count, spend quota or guarantee the next attempt will advance.

If a prefix was accepted before closure, report that prefix first. After a `closed` settlement the binding permits no more writes. A timeout or revocation after submission leaves the operation pending. Quarantine an impossible matching answer or a detected breach of the stream claim. Preserve the last committed state, recorded facts, uncertainty, backing and outstanding holds. Never retry to discover what happened.

## Decisions and changes

Apply the [ordinary claim verdicts](verification.md#what-a-verdict-means) to this exact selection and use. Record the evidence, residual assumptions, checks deferred to admission and dependencies of each result. A missing lower-provider argument is `unknown`. A reachable trace accepting the wrong prefix is `refuted`. Feed the results into [service qualification](service-releases.md#qualifying-the-writer). A currently busy stream can prevent admission even when all design claims hold.

Recheck affected claims after a change to code, configuration, dependencies or accepted premises. Loss of support closes affected new admissions. Preserve submitted work under its original binding. If faithful settlement can no longer be established, isolate it for reconciliation. Never substitute a second provider for an uncertain operation.

For the first [owner transfer](host.md#changing-owners), retain the provider and the same live stream, including unread bytes, closure, readiness and shared accounting. Wait for settlement, release and commit. Move the exclusive claim and any watch or latched observation atomically. Invalidate old claims without losing a racing signal. A provider change with work in flight needs a separate continuity argument. Retire the channel only after outstanding duties, retained ranges, watches and possible callback references are discharged or safely transferred.

This profile assumes a running host. It makes no promise that a peer drains, that an unresponsive provider eventually reports or that progress survives a crash.
