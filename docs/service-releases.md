# Apace 0 · Service releases

Design draft for [APX 1](service-image.md), [APB 1](service-build.md) and [APV 1](service-evidence.md). The [worked release](service-release-examples.md) follows two signed builds of the same writer and a switch after a partial write.

**The publisher selects a build. The operator qualifies it for a particular use. The host decides when it can take responsibility for actual work.** These decisions have different subjects and lifetimes.

Consider a six-byte writer that has already sent `ok=` from `ok=12\n`. Its replacement might implement the same code, accept the same messages and even use the same stream. Until the old owner records the three accepted bytes in its committed state, activating the replacement at cursor zero would send them again.

## One release, several decisions

Keep the [executable release key](releases.md#what-identifies-a-release). The first service profile covers one logical service per project version, one target per selection and one writer image per target. A deployment can use it for several instances.

| Question | What the answer binds |
|---|---|
| What was published? | Project, version and target → one complete signed build statement |
| Which program is that? | Signed build → APB → canonical source, turn and commit roots, plan and complete APX image |
| Can it serve this use? | Selection, deployment requirements, host and provider guarantees, policy, evidence and current authority |
| Can it take over? | Exact old and new selections and uses, direction of transfer and conditions on retained work |
| Can the switch happen now? | Actual installation and owner generations, bindings, queue, outstanding obligations and reservations |

For `service_x86_64 0` require the APB 1 emission profile, APX format 1, x86-64, `service/0` and `prefix/0`. The first checker accepts the `suffix 0` source family and `prefix_x86_64 0` interaction model. Check each version in its own role. A proof rule revision does not itself change the target. Across targets for this service version require the same canonical source and logical roots.

Keep the [publication procedure](releases.md#publishing-a-selection). Freeze the expected version, target, recipe, signed run and required approval. Check the candidate before authorizing its publication. Serialize the choice with the saved inventory. Retrying the same publication returns the recorded statement. A different signed run for an occupied key conflicts even when every product matches. Preserve that history through withdrawal and removal.

Use the existing object graph. Deployment plans, local decisions and live resources stay outside the signed selection. A corrected proof for unchanged subjects can restore support without republishing. A changed declaration, code byte or build record requires a new build. Replacing an already selected build requires a new version.

## APA 1 for service builds

[APA 0](apa.md#apa-0-on-disk) fixes its build record to APB 0. Use a distinct statement version and signature type for APB 1. Keep the issuer, event, time, object, version and signature encodings and the two-line, 1,024-byte limit. Each file records one event.

```text
File      = Statement LF Signature LF
Statement = (apa 1 (project Id) (issuer Id) (event Id) (time Time) Claim)
Claim     = (built Run) | (reproduced Run) | (released Version (build Object))
Run       = (record Object) (via)
```

Sign the complete first line including LF using the [APA signing procedure](apa.md#signing-and-checking-bytes) with payload type `application/vnd.apace.apa.v1`. Reject unknown or mixed versions. Never verify a signature by rewriting a statement. A version 0 reader must decline these files.

- **Built.** Name the length and digest of the complete APB 1, including the check report. Both stages in this profile use reference rules. Require empty `via`. An observer still has to witness the run before signing. A demand for the exact historical compiler image remains unanswered.
- **Reproduced.** Name the same complete APB after a clean comparison of all stages. This can support several runs yielding the same record. An independent observer requirement also needs evidence of separate control.
- **Released.** Name every byte of one signed `built` APA 1, including its signature. Require the same project. Derive the target and recipe through that run. Reject a link directly to an APB, a reproduction, an image or a proof.

Apply the [trust model](trust.md#delegation) to each link. Require an independently authorized policy explicitly accepting service statements. Bind builder authority to the exact recipe digest, publisher authority to the version and recipe, and reproduction authority to the exact APB. Hash the recipe line including LF. An exchange grant cannot cover this different recipe. Keep the event key of project, issuer and event ID across statement versions. Check conflicts, exclusions, freshness, withdrawals and operator independence under the request.

The worked policy uses direct issuer bindings. With delegated authority, require an explicit binding of the authority's scopes to these statement and object versions before counting them. An unsupported binding leaves the claim open. Never infer new powers from a shared key or fall back to another authority source supplied by the candidate.

## Issuing a use

Freeze the [release request](releases.md#issuing-a-request) and a concrete deployment plan before considering the answers. Give each an immutable local identity. A convenient name such as `writer` must resolve to the same contents whenever a decision is reused. Retain the contents with the decision.

| Part of the use | What to bind |
|---|---|
| Service | Accepted source and both roots, target, message representation and meaning, state invariant, initial state and failure semantics |
| Routes and authority | Instance count, permitted senders, destination of each ordered slot, exclusivity, allowed protocols, per-request limits, cumulative quotas and their accounting events |
| Environment | Host model and isolation, required provider guarantees, settlement, readiness, backing lifetime, failure and recovery assumptions |
| Capacity | Inbox places including the head, completion outside the inbox, concurrent workers, phase budgets, retained storage and any overlap during replacement |
| Observations | Required request, reply and commit behavior, safety and any progress, timing or delivery obligations with their assumptions |

For instance, bind slot 0 to the requirement “the exclusive reply stream of the client whose messages this instance accepts.” The actual stream handle, ticket, credentials and current quota balance belong to the host. A plan saying only “any writable stream” loses the relation that protects the destination.

Distinguish a fresh start from replacement of a named predecessor. A new use may reuse an existing installation's immutable objects. Recheck every changed assumption before relying on it. A model stream can qualify a model deployment. It cannot establish the guarantees of a live adapter.

## Qualifying the writer

Derive the required claims from the request, selected artifacts and use even if no proof files arrive. For this profile require the following conjunction. A stronger policy can require additional claims.

1. **Selection and authority.** Follow the exact links above and reconcile the authorized inventory with protected history. Check the selection, the eligibility of each required observer and the scope of each observation separately. One invalid signature cannot create a conflict. Missing subject bytes cannot justify choosing a different run.
2. **Source.** Require the authorized snapshot and roots. Reconstruct the whole [service plan](service-build.md#deriving-the-service-plan). Check the graph, contracts, definedness, effects, response to every legal answer and preservation of the state invariant. Include any required comparison with an accepted predecessor.
3. **Build.** Inspect the complete APB and reconcile the plan, directory, slot order, limits, resume pairings, storage and every [check disposition](service-build.md#replaying-the-decisions). Check retained requirements on their full typed domains, including rejected inputs. Justify omitted checks at their actual uses. Identify who enforces each host check. Require the reproductions specified by policy.
4. **Interaction.** Match the source, turn, commit, image and model in the [service evidence](service-evidence.md#the-claim) to the selection. Establish the exact offer before considering replies, then the pinned resume and commit for all legal outcomes. Check confined execution and resource bounds for all allowed placements. Admit alternative arguments only for the same claim. A successful rebuild cannot close a missing denial case.
5. **Deployment.** Establish that this use satisfies every premise of the program argument. Check the initial invariant, sender and route restrictions, stable stream destination, protocol revision, complete slot declarations including unused slots, quota handling and isolation. Establish the [provider's stream claim](providers.md#establishing-the-stream-claim) and check every provider dependency. Account for worst simultaneous storage and phase work under the plan. Derive only the [stream safety](service-evidence.md#from-one-turn-to-a-stream) or stronger guarantees actually established.
6. **Transfer when requested.** Check the directional relation below. Retain its conditions for admission. The release cannot supply today's queue or cursor as proof of tomorrow's transfer.

For resource claims keep the [accounting scopes](resources.md#scopes) explicit. The image gives per-entry invocation bounds. Include host work in each scheduler phase. Carry each item's costs across turns. The deployment accounts for simultaneous work, resident storage, provider retention and overlap. The host must still find suitable storage at admission. A proof that a write request fits six bytes cannot promise a quota for twelve accepted bytes or bound the number of blocked attempts.

Use the [release outcomes](releases.md#what-an-agent-receives) in priority order. Report `conflict` for a disputed selection, contradictory checked results or a changed decision context at commit. Otherwise report `rejected` for a refuted mandatory claim, `incomplete` for any unresolved mandatory claim and `qualified` only when all hold. Keep the scope visible. A missing adapter argument leaves a use incomplete. A known adapter that permits another writer on the same exclusive binding contradicts the use.

Record the exact selection, use, policy, authority heads, observations, checker versions, premises and support for each conclusion. Include missing lookups and the old selection for a transfer. Recheck them together before committing the decision. A new run can reuse facts about unchanged source and image. It needs its own authorized selection.

## Installing and starting

Apply the [installer transaction](installer.md#installing-one-selection) to the qualified use. Pin the signed selection, signed build, complete APB, source, plan, image, replayable evidence and required support. Preserve the local use, decision and history. Share identical objects by identity while keeping separate pins. An authorized installation runs no guest code and opens no route.

For a fresh instance, [prepare and admit](host.md#from-an-installation-to-a-call) the exact installed generation. Require separate operator authority. Match actual host guarantees, caller, grants, quotas, provider and reserved placements against the plan. Bind resources and publish the initial state, owner generation and routes atomically. Refuse a stale preparation. A temporary shortage can prevent a start while the deployment design still qualifies.

## Replacing a running owner

Check two questions at different times.

**Before pausing, can this release preserve the old duties?** Compare the exact running selection and use with the candidate. The first profile allows identity transfer only. Require the same `prefix/0` meaning, message length, accepted message obligations and interpretation of the cursor. Check the correspondence of routes and slots through their logical destinations. Recheck the candidate's authority ceiling, capacity plan and overlap budget. Show that the new owner preserves the promises and restrictions attached to all work allowed to cross the boundary. State any remaining predicates on the live state, such as a backlog limit. If restricting transfers to an empty queue, say so explicitly. A fresh-start decision cannot stand in for this comparison.

**At the boundary, is this transfer possible now?** Apply the [host handover](host.md#changing-owners). Check actual rights before interrupting the old owner. Close admission, pause new starts and wait for every executing phase, pending submission and recorded answer awaiting commit. An unresolved count never becomes a denial. A timeout permits no transfer. If a preparation expires, renew the checks without discarding the old work.

At the paused boundary, match the actual generations, current decisions, code holds, destination, cursor, queue, remaining quotas, active restrictions, readiness watches and reservations. Test the live predicates on this state. Move the complete obligation, invalidate stale claims, publish the new bindings and change owner together. A failed transfer leaves the previous owner responsible. Reopening it requires current authority. A parked writer keeps its readiness condition. A replacement cannot treat it as ready.

A host reporting `waiting` has yet to reach the boundary. A host refusing admission has made no switch. Neither is a new release verdict. A rollback needs its own reverse comparison against today's owner, policy and version floor. It cannot reclaim spent quota or undo confirmed output.

## Losing support

Follow the [dependencies of each decision](apv.md#reuse-and-withdrawal). A builder withdrawal can affect just one selected run. Withdrawal of a replay rule can affect every release relying on the same evidence. Use another valid derivation when available. Keep the original selection and old observations for diagnosis.

Close affected new admissions when qualification is lost. Revoke resource use according to its own grants. Preserve the old code, binding, held quota and work through settlement. If safe completion under the pinned code is still authorized, finish that obligation. Otherwise preserve the confirmed outcome and stop for reconciliation. Never redirect a callback to a newly qualified build. Removal and collection must respect the [live holds](installer.md#what-keeps-an-object).
