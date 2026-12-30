# Apace 0 · Executable releases

Design draft. The [worked release](release-examples.md) follows one reversal program from its source to a decision for an isolated APX host. The [service release profile](service-releases.md) applies the same selection and decision rules to an APX 1 writer.

**Can this exact build serve this use under the rules I supplied?** A publisher selects a build. Each consumer answers that question locally. The same release can qualify for an experiment and fail a deployment requirement.

For example, the reversal image needs 16 bytes of return stack. An eight-byte policy rules it out. A host with only eight bytes available today must decline to start a release that still meets a 16-byte policy. A reader should say which limit failed and who can change it.

## What identifies a release

| Question | Identity |
|---|---|
| Which release did I ask for? | Project ID, [version](packages.md#requirements-and-releases) and exact target. |
| Which run was selected? | The complete signed [`built` APA](apa.md#following-the-history) for that project. |
| Which products belong to the run? | The complete [APB](apb.md#three-identities) named by the build, including its references to the source, tools, plan and binary image. |
| Who authorized the selection? | Eligible `released` statements for that project, version and signed build. |
| What may I rely on now? | A local decision for that selection, request, use, policy and supporting records. |

The first profile uses one standalone program with one exported `run`. Derive the target from the APB emission profile and revision and check it against the actual image and interface. The profile fixes the instruction set, features, calling convention and host boundary. `exchange_x86_64 0` and `linux_x86_64 0` are distinct targets. A compiler change alone leaves the target unchanged.

An executable release binds the requested triple to **one signed build**. Once bound, preserve that selection. Two authorized selections of different signed build files for the same triple conflict even if the APBs and images are identical. Multiple publishers or a rotated publisher key can endorse the same selection. Adding a better proof or a reproduction leaves it intact. Publish a replacement build under a new version. Two versions can share an image.

A project version can have several targets. Require the same source snapshot and logical entry across the targets of this standalone program. Check each requested target independently. A claim covering a set of targets needs an independently specified set and complete coverage. Never infer the list from the files that arrived or silently substitute a supported target. A [source package version](packages.md#what-identifies-the-bytes) binds a package object separately.

### Following the objects

```text
publisher selection ──► signed build ──► APB ──► source, plan, image
                              │           ▲
                              │           └────  reproduction statement
                              └──► any cited tool history

APV ──► source, image, entry and execution model
```

Start with the requester's expectations. Match every repeated subject by role and exact identity. In particular, the [APV](apv.md#apv-0-on-disk) must refer to the source and image reached through the selected build. Shared source, a matching entry ID and even an identical intermediate plan cannot carry a native proof to another image. A reproduction statement names the APB. It can support several runs that made that record, but cannot identify which one the publisher chose.

Use the existing records for this experiment. A directory, archive or index can help locate the objects. Its inventory cannot say which checks are required or which keys to accept. Keep the [trust policy and protected state](trust.md#where-trust-starts) outside the submission. A portable decision from another machine is a claim to check.

Save authenticated selections even when a later program check fails. A new reader can check consistency with the history it has. To require a wider view, name the independent inventory or observation and its freshness in the request. A missing observation leaves that requirement open. Finding only one statement in a submitted directory cannot establish global uniqueness.

## Issuing a request

Freeze the following before inspecting the proposed answers. Give a local policy a revision so a later decision can identify exactly what changed.

| Input | What to specify |
|---|---|
| Purpose | Diagnose a build, prepare publication, qualify a release for a named environment, or compare a replacement with a named predecessor. |
| Expected subjects | Project, version, target, accepted source and entry, constraints on the recipe, any pinned selection and the authorized inventory to consult. |
| Program obligations | Required source decision, interfaces, allowed effects, native behavior and input domain, resource limits and units, runtime assumptions and preservation rules. |
| Origin obligations | Eligible builders and publishers, required tool history, whether to reproduce locally, required independent observers, freshness and withdrawal rules. |
| Checking rules | Accepted models, proof rules, assumptions, checker versions and work limits. Record which facts require proof and which may rely on observations. |

Policy may narrow the allowed choices. It cannot waive the language's obligations or a live host check. Derive additional claims from the actual source and target, including dependencies, providers, introduced checks and any optimization that used a proof. An agent cannot satisfy a request by narrowing its domain, dropping a target or supplying a weaker policy.

## Publishing a selection

1. **Prepare.** Check the proposed build against the publisher's rules, including the [source decision](verification.md#scope-of-a-decision), without requiring its own future release signature. An unsigned local build can be inspected by exact APB and image. Keep that result scoped to the draft.
2. **Authorize.** Bind any required approval to the exact version, target, signed build and policy. If checks pass but approval is outstanding, return [`review`](changes.md#decisions-an-agent-can-act-on) for the publication action. An APA `reviewed` statement can report objections. Check the decision itself.
3. **Select.** Serialize publication against the project's saved inventory. Recheck authority, approval and the prepared subjects before issuing the [`released` statement](apa.md#five-claims). Commit the exact signed statement and selection together before making it available. On retry return the recorded statement. Another eligible publisher can endorse the same binding. Stop on a competing binding.

This prevents a race within one inventory. Independent publishers can still disagree. Consumers reconcile the records available to them and check the selection under their own rules.

## Qualifying one target

1. **Resolve.** Read immutable copies. Match the project, version, target and any prior selection. Authenticate the publisher's choice and follow it to the build, APB and products. Apply the [authority rules](trust.md#using-a-decision) separately to each statement. Reconcile competing eligible selections with saved history. An unrelated or invalid signature cannot manufacture a conflict.
2. **Bind the source.** Require the accepted snapshot, entry, language revision and any required comparison with the predecessor. Recheck the [source obligations](verification.md#deriving-the-required-claims) or reuse decisions with unchanged premises. Verify the declared interface against the actual source and image.
3. **Check the build.** Inspect the complete record and reconcile its checks with the program and machine code. When required, [rebuild from clean inputs](apb.md#what-a-match-establishes) and compare every stage and report field. Keep local reproduction, an eligible reproduction statement and independence of operators as separate questions.
4. **Check the image.** Derive the native obligations for the exact target. Replay applicable arguments and counterexamples. Establish behavior, confinement and bounds under the named model. Compare requirements with the [environment's guarantees](environments.md#resolving-a-build). A successful rebuild cannot settle a disputed translation.
5. **Decide.** Combine all mandatory answers and recheck the request, policy, current authority and selection before committing the decision. If some subjects are missing, finish independent checks on subjects the requester can still identify. Report exactly which answers can be reused.

Bound input size, traversal, evidence search and replay. Qualification works offline with the required objects and authority records. Inspection cannot authorize fetching or running a submitted tool. A separate reproduction step needs permission to use the tools in isolation.

### What an agent receives

Use the [three verdicts](verification.md#what-a-verdict-means) per claim. Report one overall outcome in the following priority order, preserving all findings.

| Outcome | Reason and next action |
|---|---|
| `conflict` | Authorized selections disagree, the checked context changed before commit, or checked evidence contradicts itself. Stop and identify the records that disagree. Refresh a stale request. Preserve disputed histories for resolution. |
| `rejected` | A mandatory claim is refuted. Return the failed rule and witness. A repair changing the selected build needs a new selection under a different version. |
| `incomplete` | A mandatory claim is still `unknown`. Identify the missing object, uncovered case, stale observation or exhausted budget. Try another authorized way to establish that same claim. |
| `qualified` | Every mandatory claim is established for this use. Record the selection, scope and conditions for reuse. |

An absent selected build leaves a missing link. Offering a different build as that exact object fails the identity comparison. A failed optional proof contributes nothing. A checked counterexample to a required claim always matters. One valid derivation can replace another for the same claim. Each derivation needs all its prerequisites. Count alternative signers only as permitted by policy.

Keep the exact request, resolved subjects, checker and rule versions, trust revisions, observation times, per-claim evidence, assumptions, conflicts and [dependencies](verification.md#incremental-checking), including missing lookups. Show the shortest actionable reason first. Replay of an old decision explains what the reader knew then. New reliance requires current eligibility.

For example, expose the gap in the [reversal proof](release-examples.md#change-one-condition) through the checker's [local handles](verification.md#what-an-agent-exchanges). This is one possible response within a session.

```lisp
(decision (request r1) (selection b1) (policy p1) (outcome incomplete)
  (claim total_exchange unknown
    (subject source1 image1 run exchange_x86_64 0)
    (covered (length 0) (length 1))
    (missing (length 2)))
  (blocked qualification total_exchange))
```

Resolve the handles from the saved request and decision. Let the agent supply evidence for length 2 alone. Check that the bindings still match, then reconsider every dependent claim. A second copy of length 1 changes nothing.

## From a decision to a running program

Keep three facts separately for each installation. Which bytes are present? Which uses still qualify? Which generation, if any, owns live work? Downloading a replacement changes none of the running generation's obligations.

**Install.** With permission to install, stage immutable copies and the evidence needed for offline reuse in the [local artifact store](installer.md). Verify the bytes in the store. Atomically record the installation, selection and decision against the expected local state. Recheck policy, authority, time and competing selections at that point. On failure leave the previous installation intact. A failed installation cannot undo a trust update or erase a discovered conflict. Installation runs no candidate code.

**Activate.** Require a current qualification for this use and separate permission to start. Bind the [checked image](apx.md#what-a-host-must-decide) to the [actual host](host.md#from-an-installation-to-a-call), current grants and reservations for every overlapping invocation. Match the expected active generation. Commit the switch only if these conditions still hold together. A change during preparation requires another check. A failed switch leaves ownership with the old generation, subject to its current permissions.

**Withdraw.** An operator can block a selection locally. A change to authority, policy, evidence or the accepted checker can also remove required support. Stop new admissions that rely on it. Follow [dependencies](apv.md#reuse-and-withdrawal), try surviving derivations and retain unaffected facts. Preserve the binding and the decision history. A project withdrawing a builder's entire recipe grant may affect several releases. APA 0 has no publisher event for recalling just one version.

**Roll back.** Treat returning to an earlier build as a new activation. Pin its original selection, apply today's rules and enforce any version floor or separately authorized rollback exception. Keep the latest authority head and exclusions. Compare with the generation actually running. Verify that it can transfer its current state and accepted work to the older code. If that is impossible, drain under an authorized plan or keep the work paused for recovery.

### A switch with unfinished work

APX 0 has only isolated calls. For [two releases of the same writer](service-release-examples.md#switch-after-three-bytes), consider replacing an owner that offered `ok=12\n` on a stream. Even an identical replacement must wait for [settlement](effects.md#dispatch-and-settlement). If the stream accepted three bytes, commit cursor 3 and transfer the obligation to send `12\n`. When the count is uncertain, quarantine that work. A rollback cannot undo bytes already sent.

Check the [handover](concurrency.md#cancellation-and-upgrades) in both directions. A replacement that can request eight bytes still needs a grant covering eight, even if three remain in this reply. A rollback to a six-byte writer must also account for longer replies already accepted. Refuse a switch that would lose work, duplicate an effect or leave two owners.
