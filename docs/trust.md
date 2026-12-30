# Apace 0 · Trust and authority

Design draft for [APA attestations](apa.md). The [worked cases](trust-examples.md) use the same signed reversal build through a change of publisher key, a compromise and the withdrawal of build authority.

**Who may tell me what, about which bytes, for this decision?** A build service can report what it ran. A publisher can select a run. Either can be wrong. The requester decides which observations to rely on and what must be checked independently.

Suppose a publisher replaces a key. A reader already has a release signed by the old key. Three questions need different records.

| Question | What answers it |
|---|---|
| Why did I accept this release yesterday? | The saved request, authority records, evidence and local decision from yesterday. |
| May I use that statement for a new decision? | Today's policy, current authority records and exact signed statement. |
| Did the publisher have permission when it signed? | Reliable evidence of when it signed and of the authority in effect throughout the possible signing interval. |

The third answer can remain `unknown` even when the first two are established. A new authorization can cover existing work. It cannot establish a historical fact retroactively.

## Where trust starts

The requester supplies the following inputs outside the candidate. A project can propose changes to them. Accepting a proposal requires existing authority to change the corresponding input.

- **Local policy.** Pin the intended project, use, expected inputs and release, required claims, acceptable observers and any requirements for independent control, time or publication history. Set an upper limit on what may be delegated. Local exclusions always win.
- **Starting point.** For each project, enroll the exact first authority snapshot by its body digest through an independently authenticated decision. For example, an administrator can provision it with the checker. An agent reading a checkout can display a proposed pin. Reading it cannot install it.
- **Local state.** Protect the latest accepted revision and digest, earlier decisions, known conflicts, withdrawn keys and any required time or inventory records from replacement by the candidate. Keep this state outside disposable build caches.

The trusted implementation includes the reader, signature library, policy evaluator, protected state and any clock or independent observer used by the decision. Record those dependencies. A compromised local checker can misreport the answer. A compromised project authority can lie within the power the requester delegated.

An unrecognized project still permits inspection, [rebuilding](apb.md#what-a-match-establishes) with separately authorized tools and [proof replay](apv.md#checking-a-release). Missing authority blocks decisions that require it. Checking a file never enrolls a key, fetches dependencies or grants permission to run.

## Delegation

In the snapshot profile each project has a set of **root keys** and a threshold. Together they authorize complete, numbered snapshots of the project's delegations. They delegate directly to issuers. Issuers cannot appoint other issuers, replace roots or change the requester's rules. Keep root keys separate from everyday signing and build environments.

An issuer has a stable ID within the project. Bind that ID to a public key and a list of exact permissions. A new principal gets a new ID. The same principal can rotate its key. A person's display name, a repository location and a key in an APA each fall short of an identity binding.

| Permission | Match against the signed claim and its resolved subjects |
|---|---|
| `authored` | Exact standalone source. |
| `built` | The [recipe](apb.md#three-identities) of the named APB, including source, entry, target, tools and choices. The result is still subject to checking. |
| `reproduced` | Exact APB or exact revision 0 seed manifest, according to the claim. |
| `reviewed` | Exact subject and review rules. Inspect the signed report separately to learn the outcome. |
| `released` | Exact version and recipe reached through the selected signed build. Resolve the selection to the exact build, record and image required by [APA](apa.md#following-the-history). |

Every field of one permission must match. Never assemble one from parts of several grants. A grant from one project has no force in another. For a tool supplied by another project, check its own authority and the consumer's permission to rely on it. Follow the same rule at every link. An upstream [package release](packages.md#requirements-and-releases) cannot decide adoption for a consumer.

**Independence belongs to the request.** Record which people or services control the keys and environments, using evidence the requester accepts. Count the same controller once even across projects, key changes and aliases. If the relationship is unknown, leave independence open. A threshold of keys establishes a key count. A policy requiring different operators also needs evidence of separate control. Track common tools and ancestry separately. See [SLSA's verifier expectations](https://slsa.dev/spec/v1.2/verifying-artifacts#forming-expectations).

## Authority snapshot 0

This optional interchange format lets offline readers replay a project's delegations. A local decision can instead pin the [issuer bindings directly](apa-examples.md#supply-a-test-policy). In either case the requester chooses the authority source before examining a candidate. A candidate cannot switch modes.

```text
File       = Body Signature LF { Signature LF }
Body       = Header LF Roots LF { Issuer LF } { Keep LF } { Revoke LF }
Header     = (trust 0 (project Id) (revision U32) (previous Predecessor) (expires U64))
Predecessor = none | Digest
Roots      = (roots U32 Key { Key })
Issuer     = (issuer Id Key Scope { Scope })
Scope      = (authored Source)
           | (built Recipe)
           | (reproduced Record)
           | (reproduced Seed)
           | (reviewed Subject (rules Object))
           | (released Version Recipe)
Recipe     = (recipe Digest)
Keep       = (keep Key Object)
Revoke     = (revoke Key)
```

Use [APA 0](apa.md#apa-0-on-disk) for the remaining forms, byte encodings, decimal ranges and spacing. Each record occupies one ASCII line with a final LF. Hash the complete first line of the APB including LF for `Recipe`. A `Keep` object names the entire signed APA. Use the [ordinary digest convention](packages.md#what-identifies-the-bytes).

Order root keys and each issuer's scopes by their serialized ASCII bytes. Order issuers by ID, keeps by key then digest, revocations and signatures by key. Require strictly increasing order in each group. Reject repeated IDs, repeated issuer keys, duplicate kept objects, unsupported forms, noncanonical bytes and trailing data. Bound a file to 64 KiB, the root set to 16 keys and the signatures to 32. Require a threshold from one through the size of the root set.

The body ends immediately before the first signature line. Its digest identifies the revision independently of which threshold signatures were collected. Use [APA's signing procedure](apa.md#signing-and-checking-bytes) with the distinct [DSSE](https://github.com/dsse-lf/dsse/blob/master/protocol.md) type `application/vnd.apace.trust.v0` and the exact body, including its last LF. Each root signs the same bytes. Verify the immutable bytes subsequently parsed. Retain the supporting signatures alongside the body.

### Advancing the snapshot

1. For revision 1 require the enrolled project and body digest, `previous none`, no keeps and the stated root threshold. Self-signatures alone cannot establish the starting point.
2. From revision `n`, accept only the same project's `n + 1` naming the exact body digest of `n`. Check the addition without wrapping. Require the **old and new** root thresholds over the proposed body. Count only valid signatures from locally eligible keys, at most once per key in each set. A key present in both sets can count in both. Apply any stricter local requirements for root changes.
3. Check the key and withdrawal rules below. Persist each authenticated successor and its predecessor link atomically against the head just checked. An incomplete later step cannot undo a withdrawal already accepted. A repeated body adds no revision. An older body cannot replace the head.
4. If two different successors satisfy the transition from the same authenticated predecessor, retain both and suspend reliance on that history pending independent recovery. Check for forks against saved history even when the reader has advanced. An invalid or insufficiently signed alternative cannot create a conflict.

The sequence and two thresholds follow [The Update Framework's root update rules](https://theupdateframework.github.io/specification/latest/#update-root). This profile covers authority for Apace statements. It leaves repository distribution, monitoring and recovery channels to the deployment.

**Freshness.** A successor takes effect on acceptance. `expires` is an exclusive upper bound in Unix seconds. Authenticate expired intermediate revisions to reach a successor. Never use an expired head for new reliance. Require a trustworthy decision time strictly below the bound, any minimum revision or independently pinned head the requester demands, and any required evidence of recent updates. A missing step blocks advancement. A stale or missing time source leaves freshness `unknown`. Clock rollback cannot reopen an expired decision.

An offline reader cannot detect a withheld successor from the current signatures alone. An unexpired head permits use only within the requester's tolerance for that delay. If the request requires a more recent independent observation, preserve it for offline use or leave that requirement open. Bound revisions, bytes, signatures and work per update. Resume at the last authenticated head.

### Rotation and withdrawal

Each snapshot replaces the entire permission list. Removing a scope stops reliance through that scope, including for statements received earlier. A newly added scope can cover an existing statement for a new decision. Recheck every other requirement.

- **Rotate.** Bind the issuer to a fresh key and restate the scopes it may exercise. Use at most one active key per issuer in this profile. A previously bound key absent from the current issuer list is retired. Never reassign an issuer key to a different ID or exchange root and issuer roles anywhere in this history.
- **Keep one statement.** When retiring a key, the roots can explicitly preserve one exact APA by key, byte length and digest. Require a retired issuer key and a matching verified APA. At use, show that the preceding snapshot either granted that key and issuer the matching scope or kept this same file. Follow consecutive keeps back to the original grant. Check historical scope against those records, then apply current exclusions and recheck every supporting event under current policy. Missing subject bytes prevent use of that keep without blocking installation of other withdrawals. A keep gives no power to sign another statement.
- **Revoke.** List a compromised issuer key in `revoke`. Revocations are cumulative. Every successor must repeat them. A revoked key cannot occur in a root, issuer or keep entry. Reject a successor violating these constraints. Locally distrusted keys are ineligible immediately, even before the next project update. Past signatures remain available for diagnosis.
- **Recover.** Replace a lost or compromised root below threshold using the remaining trusted quorum and the new quorum. If control of a quorum is lost or suspect, the state was rolled back, or a fork is confirmed, suspend new reliance. Reenroll through an independent administrative decision. Record the break, preserve exclusions, known release selections and prior decisions, and reassess affected work. Neither branch can choose its own recovery.

APA 0 carries no independently witnessed signing interval. The issuer's `time` field cannot settle whether a signature preceded withdrawal. A trusted [timestamp](https://www.rfc-editor.org/rfc/rfc3161.html#section-1) for the signed file can supply an upper bound. If authorization also required a lower bound, supply independent evidence for that bound too. A `keep` is an explicit present decision about exact bytes. It supplies no evidence of signing time.

## Using a decision

The [worked APX release](release-examples.md#withdraw-the-builder) shows which answers survive when the roots withdraw a builder's permission.

Check the [APA signature and subjects](apa.md#what-a-signature-can-establish) against the request. Resolve the project's current snapshot, apply exclusions and match the issuer, verified key and scope or exact keep. Check linked events separately, including the selected build and required tool history. Reconcile [conflicting selections](apa.md#following-the-history) with the retained inventory. Losing trust in a publisher never frees an occupied version for silent reuse.

Report the [verdict](verification.md#what-a-verdict-means) for **this statement's eligibility** separately from the event it describes.

| Finding | Eligibility under the request |
|---|---|
| Fresh authority, matching key and scope or keep, required subjects and links checked, no exclusion | `established` |
| Revoked key, explicit exclusion, or a complete current list that omits the needed permission | `refuted` |
| Authority source unavailable, required link missing, freshness uncertain or history disputed | `unknown` |

A known exclusion suffices to reject that path even if other checks are incomplete. A rejected statement cannot refute that the build ran. Try eligible alternatives for the same requirement, preserving conflicts. Show the shortest failing path, the required permission and the revision used. A signature cannot turn an unresolved program claim into a proof.

Keep the request, policy revision, authority heads, matching grants, exclusions, subject identities, time basis, observations and results in the local decision. Include failed lookups. [Invalidate affected decisions](apv.md#reuse-and-withdrawal) on a change or expiry. Preserve independently checked source and image facts. At publication or admission, recheck the heads, policy, freshness and selected bytes atomically with the action. A concurrent withdrawal requires a new decision. The host controls [live authority and settlement](effects.md#dispatch-and-settlement).
