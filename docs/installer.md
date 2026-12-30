# Apace 0 · Installer and local artifact store

Design draft for [executable releases](releases.md). The [worked installation](installer-examples.md) uses the signed reversal program and a small Apace model.

**Installing a release makes its checked bytes available offline. Starting it is a separate decision.** A machine can have two versions installed, be allowed to start only one and still owe work to the other.

For example, an operator removes a release while a call is finishing. Stop accepting calls through that installation. Keep the image and its supporting records until the host releases them. Another project may still need the same source, planner and plan. The installer should be able to explain what kept each object.

## First profile

Start with one private store, one local authority for changes to its catalog and one target per install. Use the qualification rules for the selected [standalone program](releases.md#what-identifies-a-release) or [service](service-releases.md#installing-and-starting). Accept immutable inputs supplied locally. Keep the store usable without a registry, a network connection or the publisher. A missing input produces a request for that exact object. Acquisition, reproduction, enrollment and activation each need their own authority.

Use the existing APX, APB, APA, APV and trust records. A directory can carry them. There is no new release manifest, install script or executable hook. The installer never invokes a candidate or a tool named by it. An independently authorized builder can supply the results of a required [reproduction](apb.md#what-a-match-establishes).

Give the host a small storage contract. It must be able to hold immutable bytes, read a consistent catalog, serialize changes with collection and commit a group of changes durably or leave all of them out. These are requirements on the host. The file layout and database are local choices. A small implementation can keep bytes and catalog entries in the same transactional store.

## What the store names

| Record | Key | Meaning |
|---|---|---|
| Object | Byte length and [digest](packages.md#what-identifies-the-bytes) | One exact byte string in this store. |
| Reference | Role and object key | What the reader expects those bytes to mean, such as source, planner or image. |
| Selection | Project, version and target | The signed build chosen for this release and the history supporting that binding. |
| Installation | Local profile, selection key and intended use | A removable pin on the selected build, a complete set of objects and the local decision. |
| Decision | Local record ID | Exact request, subjects, policy, assumptions, verdicts and dependencies at a particular check. |
| Hold | Local owner and unique operation or generation ID | Objects that must remain available while a reader, check or running host uses them. |

Advance the local generation on each commit, including removal. Keep the last generation for an empty location. An old remove request cannot delete a later reinstall of the same bytes. Versions coexist. A name such as `current` can be an operator preference, but it cannot identify an object, retarget a release or select the next owner of live work.

### Comparing bytes

Compute keys in the store over the bytes that readers will receive. Use the entire binary image, canonical source, whole APB, each exact evidence file and each complete signed APA. Store the full signed trust snapshot and also index the [body digest](trust.md#authority-snapshot-0) used for its revision. A recipe line or authority body has a different role from the enclosing file. An APV header identifies its subjects. Several different proofs can refer to those same subjects.

Check the role, syntax, version and required links on every use, even for a previously stored object. Equal bytes can share storage within one access boundary. Sharing never transfers permission, evidence coverage or the right to discover another user's files. Knowing a key grants no read access.

Copy bounded input streams into private storage. Derive storage locations locally. Refuse ambiguous members, escaping paths, links to external storage, special files and inconsistent sizes. Parse the immutable copy once captured. Never qualify a path and reopen that path for execution. On a duplicate key verify the existing copy and compare the actual bytes before sharing it. Isolate a discrepancy for diagnosis. Never overwrite bytes a reader could be using.

## What keeps an object

A **pin** is an explicit obligation to retain bytes. Keep a list of the exact objects each pin needs. A reference that merely identifies an earlier subject need not keep that subject forever.

| Owner | What survives |
|---|---|
| Protected history | Enrollment, policies, authority transitions and signatures, exclusions, known selections, disputes, decision records, operation outcomes and version floors. Preserve the signed statements and build records needed to check those bindings. |
| Installed use | Everything needed to recheck that use offline under the recorded rules, including any required reproduction inputs. |
| Explicit retention request | The declared objects for a build, investigation, rollback or full historical replay, for as long as the request requires. |
| Preparation or live hold | The exact set captured by the owner until commit, safe cancellation or confirmed release. |
| Derived cache | No retention rights. Indexes, search results and cached proofs may be discarded and reconstructed. |

**Compute the installation set from the request.** Follow the selected [publisher and build statements](apa.md#following-the-history) through the APB to the exact source, tools, plan, image and report. Include required tool history, observations, review material and the evidence actually used. Include package objects and the lock when a profile uses them. Match roles and identities at each edge. Resolve a digest-only reference against an independently bound subject. Bound the walk, reject forbidden cycles and count shared objects once.

For each mandatory claim keep a complete checked derivation with **all** its premises. Track alternatives separately. Record the [facts read during replay](verification.md#incremental-checking), including missing lookups, inventory revisions, accepted rules, checker identity, provider assumptions, time basis and expiries. A lookup for an absent object is a dependency on the answer to that query. It cannot pin nonexistent bytes. An extra file cannot create a requirement or force the store to retain arbitrary data.

Separate the local checking environment from the submitted objects. Identify the trusted checker, accepted reference rules and services that must already be available. If one becomes unavailable, report the gap. An offline copy cannot produce a fresh time observation, guarantee that no update was withheld or authorize running a build tool.

Protected history must survive uninstall and cache loss. It explains past decisions and prevents reuse of an occupied version. If the operator requires full replay after removal, pin the replay inputs independently before dropping the installation. Otherwise report exactly which objects a later replay would need to reacquire.

## Installing one selection

1. **Plan without writing.** Resolve the [request](releases.md#issuing-a-request) against the expected profile and generation. List reusable, missing and new objects by role, blockers, space and the separate authorities needed. Planning changes no trust, pins or live state. A plan is an estimate against a snapshot.
2. **Record history.** For an authorized operation, apply authenticated [trust transitions](trust.md#advancing-the-snapshot) and record eligible selections and conflicts independently of the installation. Check the right to record each change. Preserve withdrawals and disputes even if a later step fails. Never import a candidate's local decisions as protected state.
3. **Stage.** Reserve space, acquire holds on reused objects and verify new copies. Publish each immutable object with its staging hold or keep it private until both can be recorded. Nothing in staging appears installed. Check the complete set against the actual stored bytes.
4. **Qualify.** Require a [qualified release decision](releases.md#qualifying-one-target) for this exact use. Bind the preparation to its request, observed installation generation, selected build, object set, dependencies and authority heads. Report a missing object, a denied action and a refuted claim separately.
5. **Commit.** Serialize with every writer that can change a premise. Recheck install permission, generation, competing selections, policy, authority, trusted time, exclusions and all other mutable dependencies. Verify that the held bytes are still the verified copies. If a premise changed, stop and recheck the affected claims. Otherwise commit the installation, decision, new generation, retention pins and operation receipt together. Release staging holds only once the new pins protect the objects.

Keep expensive checks outside the commit. The store can compare immutable object handles and revision numbers for each dependency at commit. A replacement must change the relevant revision even if the value later returns to its old contents. Never wrap a generation counter. A failed attempt can leave verified objects available for reuse, but cannot partially replace an installation.

Reserve for temporary copies, distinct new data, metadata, the commit itself and concurrent holds. Check arithmetic and bound work before accepting input. Do not count a proposed removal as free space until collection succeeds. Keep capacity for protected updates separate. If a known withdrawal or conflict cannot be durably recorded, suspend affected reliance until the history can be recovered.

### What an agent receives

Report the outcome of the requested action separately from the [release verdict](releases.md#what-an-agent-receives). For example, a release can qualify while the store lacks space to install it.

| Question | What to return |
|---|---|
| Can I install this? | Exact selection and use, expected generation, required and missing objects, estimated additional bytes, qualification and outstanding permissions. |
| What changed? | Operation ID, outcome, resulting generation, decision ID and pin changes. An identical current installation can return `unchanged` after checking its premises. |
| Can I start it? | Current installation and generation, qualification for this use, first stale or failed dependency and any remaining host checks. Only admission can acquire live rights. |
| Why is this object still here? | Each authorized reason for retention and the chain from its owner to the object. Count bytes once. Report space available after removal separately from space still held. |

For a blocked operation identify the next useful action, such as supplying a particular planner, renewing a freshness observation or refreshing a stale request. Never substitute a different version or evict another pin to make the request succeed.

### Retry after a lost reply

Bind an operation ID to the local caller, action, complete request and starting generation. Record its outcome in the same commit as the change. Serialize retries of the same operation. An identical retry returns the historical receipt and reports the current state separately. Reusing that ID for a different request is a conflict. If the outcome is uncertain, recover the catalog before deciding whether to retry. Never infer success from an object found on disk.

For example, a commit succeeds, the reply is lost and an operator removes the installation. A retry can return this local view using handles for the request and decision.

```lisp
(operation install7
  (receipt installed (generation 1) (decision d1))
  (current absent (generation 2)))
```

Only a fresh authorized request can reinstall it. A receipt has no power to advance the current generation.

## Opening and removing an installation

**Open.** Resolve the exact installation and acquire a hold before exposing its contents. Verify stored bytes or rely on an integrity guarantee for that exact immutable copy. For execution, require current qualification and [live admission](host.md#from-an-installation-to-a-call). Recheck the expected installation, authority and host generation atomically with admission. Hand the host the checked image under its hold. A read handle alone grants no permission to start.

**Recheck.** Invalidate uses affected by a withdrawal, changed rule, new counterexample or expiry. Block new admissions through stale decisions immediately, even if background rechecking has not run. Keep the installation visible with the reason. Reuse independent claims. A new proof can replace an old one by committing a new decision and pins for the same selection. Keep the previous inputs until the switch succeeds.

**Remove.** Verify the caller's authority and expected generation. Atomically detach that installation and record the removal. A racing admission must acquire its own hold and commit before removal or fail. Removing a pin never cancels work. The host keeps its hold through [settlement and handover](concurrency.md#cancellation-and-upgrades). A rollback uses the previous selection under current rules and needs a new admission.

### Collection and recovery

Collect only objects outside the union of protected records, installation pins, explicit pins and holds. Under the same serialization as adding a pin, check reachability again before retiring each object. Prevent new readers from acquiring a retired copy. Reclaim only that copy. If a later import restores the same bytes, a delayed deletion must never reach the new copy. A cached reference count or a scan started earlier is insufficient. When the root set is uncertain, defer collection.

| On restart or inspection | Action |
|---|---|
| Private or staged objects without a committed installation | Ensure the previous writer can no longer commit, then discard its abandoned preparation. Preserve independent history and other holds. |
| Committed change with no reply | Recover the complete change and receipt. Query current eligibility separately. |
| Host stopped responding | Retain the hold until the host proves release or recovery accounts for the outstanding work. A timeout or installer restart cannot settle a call. |
| Missing or damaged object | Block dependent use. Identify the role, key and affected installations. Restore a verified copy under the same key and recheck before admitting new work. |
| Lost cache or index | Rebuild from retained inputs. Recheck claims without trusting imported verdicts. |
| Missing, disputed or rolled-back protected history | Suspend affected use and collection. Follow [independent recovery](trust.md#rotation-and-withdrawal). A scan of signed files cannot establish the latest accepted head. |

The first experiment assumes a trusted local storage provider. It tests transaction boundaries and retention. Detecting a rollback of the entire store requires a trusted observation outside that rollback domain.
