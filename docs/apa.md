# APA · Apace attestations

Design draft for the origin of an [Apace build](apb.md). The [worked cases](apa-examples.md) follow the development seed through two builds of the same Linux executable and a simulated release. [APA 1](service-releases.md#apa-1-for-service-builds) applies the event model to service builds with its own payload type.

**Which build did the publisher choose?** Both runs produced the same executable, plan and build record. A publisher signing just those bytes would leave both answers possible. Give each run its own signed statement and have the publisher name one of them.

An APA records one issuer's claim about one event. Keep it outside the source, [image](apx.md), build record and [verification evidence](apv.md). A later observation adds a file. It leaves the earlier bytes intact.

## What a signature can establish

Separate four questions. A checker can answer the first even without a project policy.

1. **Signature.** Does this public key verify this exact statement?
2. **Identity.** Who controls the key according to the requester's records? Does that match the named issuer?
3. **Authority.** Does the requester's [trust policy](trust.md) cover this issuer, claim, project, subject and period? What does the requester trust the issuer to observe?
4. **Corroboration.** Do the subjects match the requested bytes? Does policy also require a local replay, an independent observer or evidence of time?

An authenticated builder can be mistaken or dishonest. State the reliance on that builder in the answer. Even a fully supported build history cannot distinguish two identical copies, establish who made the first copy ever or show how one reached a particular machine. Delivery would need its own observations.

## Five claims

| Claim | What the issuer says |
|---|---|
| `authored` | I contributed to the named source snapshot. This leaves room for other contributors. |
| `built` | I ran the recipe and produced the complete named APB and its products in this invocation. |
| `reproduced` | I repeated a specified build from its inputs and compared every required byte successfully. |
| `reviewed` | I examined this subject under these rules and recorded my findings in this report. The report can contain objections. |
| `released` | I authorize distribution of the image from this particular signed build as this project version for its target. |

Check permission for each claim separately, even when one issuer fills several roles. A publisher can choose a build without writing the source. A reviewer can find a fault. The [checker](verification.md#what-a-verdict-means) still decides the program's obligations. Publication, delivery and permission to execute are separate decisions.

### Observing a build

Freeze the recipe before emission. Have the observer assign a fresh event ID, supply or measure the inputs, follow the stage boundaries and capture the completed products. Compare the tool images actually used, the source, plan, image and report with the APB before signing. Keep signing credentials outside the compiler and user-controlled build steps. For a service, bind the issuer to a specific build environment and its isolation guarantees in the verifier's policy. See the [SLSA build platform requirements](https://slsa.dev/spec/v1.2/build-requirements#build-platform).

Sign `built` only for a run the issuer observed. To claim `reproduced`, start fresh, keep expected products out of the production steps and perform the [full APB comparison](apb.md#what-a-match-establishes). An old record can be reproduced even if its original builder is unknown. A failed comparison should preserve the first difference for diagnosis. It cannot yield a successful reproduction.

The **record** identifies the complete APB, including the final LF. Resolve the exact source, entry, target, tools, plan and binary image through that record. Signing the recipe alone leaves the output open. Signing only the image loses the [source distinction](apb-examples.md#different-recipe-identical-image).

The **via** list records which earlier events supplied tools to this run. Each reference names an entire signed APA, including its signature. Match the earlier output to the named tool role in the new APB. The issuer asserts that it used that output. Equal bytes alone cannot supply a missing link. An empty list makes no claim about tool history.

## APA 0 on disk

Use one file per event. The first line is the statement and the second carries one public key and signature. The grammar wraps for display. Square brackets mean optional.

```text
File      = Statement LF Signature LF
Statement = (apa 0 (project Id) (issuer Id) (event Id) (time Time) Claim)
Time      = none | U64
Claim     = (authored Source)
          | (built Run)
          | (reproduced Run)
          | (reproduced Seed)
          | (reviewed Subject (rules Object) (report Object))
          | (released Version (build Object))
Run       = Record (via [ (planner Object) ] [ (expander Object) ])
Subject   = Source | Record | Seed
Source    = (source Object)
Record    = (record Object)
Seed      = (seed 0 Object)
Object    = U32 Digest
Signature = (ed25519 Key Sig)
```

Use [canonical lists and 128-bit IDs](graph.md#text-in-git). Project, issuer and event are distinct roles, independent of definition IDs. Use unsigned decimal integers of the indicated bit width without leading zeroes except `0`. Use the [package version triple](packages.md#requirements-and-releases), excluding the reserved upper bound. A reported time counts whole seconds since the Unix epoch in UTC. Use `none` when no time is asserted.

An object gives byte length and [digest](packages.md#what-identifies-the-bytes) in that order. The role determines the bytes. Use a complete canonical standalone source, a complete APB 0, the exact seed manifest below or a complete APA 0. Review rules and reports are immutable byte strings. The request must specify how to interpret them before relying on their contents.

Write exactly two ASCII lines with canonical spacing, including both LFs. Limit a file to 1,024 bytes. Reject unsupported versions, malformed or noncanonical encodings, missing, repeated, unknown or reordered fields, invalid lengths and trailing data. Decode hex in printed byte order. `Key` is `k` followed by 64 lowercase hex digits for the raw public key. `Sig` is `s` followed by 128 lowercase hex digits for the signature.

### Signing and checking bytes

Use the [DSSE v1 protocol](https://github.com/secure-systems-lab/dsse/blob/master/protocol.md) with the fixed payload type `application/vnd.apace.apa.v0`. The body is the entire first line **including its LF**. Apply ordinary [Ed25519](https://www.rfc-editor.org/rfc/rfc8032.html#section-5.1) from an established library to the DSSE pre-authentication encoding. For the [first build](fixtures/apa/build.apa), the exact prefix before the opening parenthesis is the following ASCII text followed by one space.

```text
DSSEv1 28 application/vnd.apace.apa.v0 404
```

Compute the final decimal count from the body bytes for each file. Append the body directly after the space. Pass those bytes to the library once, with no additional hashing or normalization. Verify against the offered key and parse the very same immutable body. Compare the verified key with the independently expected key for that issuer. The second line supplies no authority.

APA uses its own [storage encoding](https://github.com/secure-systems-lab/dsse/blob/master/envelope.md#other-data-structures). A DSSE envelope can carry the identical type, body and signature. Preserve the raw public key separately for round trips. Translating the body to an [in-toto statement](https://github.com/in-toto/attestation/blob/main/spec/v1/statement.md) requires a new signature. Keep the original APA for references to its exact file bytes.

## Following the history

**Build.** Require the exact APB and match the requested source, target, choices and complete image. For each `via` entry follow either a `built` or `reproduced` run whose APB image matches the tool, or the corresponding output of a seed reproduction. Require independent authorization for each issuer in its own project and permission to use that producer here. An APX reference expansion has no pinned expander. Reject an expander link for it. A policy requiring every tool image remains unsatisfied.

**Seed.** The first profile starts at the [development seed](../bootstrap/seed/0/readme.md#what-the-first-build-trusts). The object in `seed 0` is the exact [manifest](../bootstrap/seed/0/sha256sums) including its last LF. Pin the expected manifest independently. Compare its entries against the fixed input set for this revision. Treat paths as labels within that set. A manifest never instructs a reader to open arbitrary paths or run a command.

To issue this claim, check every manifest entry and recover the planner from the saved expander and planner plan. Use fresh invocations for the two [source rebuilds](../bootstrap/seed/0/rebuild.md#rebuild-both-tools-from-source). Compare the planner plan and expander image against the saved inputs and the recovered planner and expander plan against [the expected digests](../bootstrap/seed/0/products.sha256). Compare both rounds' complete plans and images directly.

The outputs available to `via` are the final planner and expander images. The claim covers these comparisons only. Earlier [seed ancestry](../bootstrap/seed/0/readme.md#origin), independent reconstruction and qualification remain separate.

**Release.** Resolve `build` to one complete `built` APA for the same project. Follow its APB to the image and target. For this standalone profile one project, version and target select one signed build. Multiple publishers can issue separate statements for the same selection. A [source package release](packages.md#requirements-and-releases) has its own identity and authority.

Compare the selection with previously accepted records and any independent inventory the request requires. Two authorized selections of different builds for the same project, version and target stop qualification, even if their images match. Never resolve a conflict by picking the later timestamp. A single supplied history cannot establish that no conflicting release exists.

## Deciding what to accept

1. Start with the independently issued request. Pin the project, expected inputs and release, eligible issuers and keys by role, acceptable builders, required observations, independence rules and any time or rollback limits. A local policy can allow an unsigned development build. Keep the origin answer visible.
2. Inspect files as bounded data offline. Check framing, signatures, statements, issuer bindings and subject identities. Follow typed links with limits on depth, object count, total bytes and work. Reject cycles. Sharing a predecessor is allowed. Fetching, executing a compiler and contacting a log all require separate authority.
3. Count an event once. Its name is the triple of project, issuer and event ID. A fresh invocation needs a fresh ID even if it reproduces every byte. Two authenticated statements under the same name with different bodies conflict. Keep both and stop relying on that event. Ignore unauthenticated claims of conflict. Use the exact signed file for a reference even when another signature covers the same body.
4. Count independent support by the principals and environments the policy recognizes. A second key, event, checkout or execution on the same service cannot establish separate control. Record shared dependencies such as a common compiler seed. Independence of operators and diversity of implementations answer different questions.
5. Apply the [ordinary verdicts](verification.md#what-a-verdict-means) per question. A wrong digest refutes a proposed byte match. An invalid signature excludes that statement. It cannot refute the occurrence of a build. Distinguish [a missing permission from missing authority records](trust.md#using-a-decision). Missing trustworthy observations or an exhausted budget leave dependent claims `unknown`. Report the first unsupported link and retain other valid answers. Require every mandatory claim and resolve conflicts before qualification.

Retain the verified statements, their subjects and dependencies, the policy revision, the authority records used and any time evidence with the local decision. Check the [program obligations](apv.md#checking-a-release) separately. An APA cannot discharge a proof or grant host access.

### Time and withdrawal

Treat `time` as the issuer's account of the event. A separately verified [timestamp](https://www.rfc-editor.org/rfc/rfc3161.html#section-1) over the **complete signed file** can establish that the signed statement existed by a particular time. It cannot date the build precisely or establish first publication. Timestamping just the executable leaves the age of the signature open.

For public audit, a policy can require [log inclusion](https://docs.sigstore.dev/logging/overview/) for a commitment to those same bytes. Retain the inclusion proof and authenticated checkpoint. Check consistency with the view the requester already trusts when required. An inclusion proof alone says nothing about omitted history or conflicting views. APA 0 leaves receipt formats to the chosen service. Private builds need no public submission.

Reevaluate affected decisions on a [key change or withdrawal](trust.md#rotation-and-withdrawal), policy change or newly discovered conflict. Keep old statements intact. A replacement key needs an external binding. Never use an issuer's own time to place a signature before a cutoff. Where policy allows older signatures, require evidence sufficient for the entire applicable time condition. If current authority or freshness cannot be established offline, report that gap. Preserve independent [reproduction and proof results](apv.md#reuse-and-withdrawal).
