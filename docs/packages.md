# Apace 0 · Modules, packages and dependencies

Try the [local package implementation](../apps/package/readme.md) for a working subset with explicit imports, version ranges and a lock.

Design draft for the [program graph](graph.md), [change model](changes.md) and [build](compiler.md). The [worked cases](package-examples.md) follow a library update from selection to a counterexample in an unchanged application.

**Keep a call bound to one definition. Choose its revision once for the whole program.** An agent can replace a library, find the callers that actually need attention and show the consequences without rewriting a single call site.

| Unit | Decision it owns |
|---|---|
| Definition | Which function, type or specification does this ID denote? |
| Module | Which definitions belong together, and which may other modules name? |
| Package | Which modules are released together, what do they expose and which other packages do they use? |
| Lock | Which exact dependencies does this root use, including indirect ones? |
| Resolved snapshot | Which definition revisions, ownership and bindings does this check or invocation see? |

A module has no initialization, state or runtime identity. A package contains source. Images, providers, deployments, evidence and grants have their own records. One compiler invocation can optimize across a module boundary while the checker still enforces who may name each definition.

The [standard library](standard-library.md) uses the same rules. Its [field reader example](standard-library-examples.md#replaying-a-selection) imports a function and a specification from one package and locks a second package indirectly.

## Membership and visibility

Keep the [source files](graph.md#text-in-git) as they are. Give a packaged project one separate manifest, `apace.pkg`. A workspace supplies the explicit set of files for each package. File order, directory names and discovery order carry no meaning. A project without a manifest remains one standalone program with a single implicit module and no external dependencies. Assign explicit identities before distributing it as a package.

For example, split the existing [generic table](generic-examples.md#lookup-and-insertion) into two modules without editing its source.

```lisp
(package 0 @cc3f77c2f6cc4a10af8473d4a3273106
  (label tables)
  (requires)
  (modules
    (module @27e89c57d8094cd0bc8bf828e881c42d
      (label search)
      (members @19fa5bb9514346289fd53193a898efc1
               @57ca77da77114b72aa3f44704c80f681)
      (share @19fa5bb9514346289fd53193a898efc1
             @57ca77da77114b72aa3f44704c80f681)
      (expose))
    (module @b54a397a8cca4728905515404c93d1f7
      (label insertion)
      (members @14fbb496bfdb4035b87e35e3002211c7
               @8d299476f3cc4543a2312670e0c24e02)
      (share)
      (expose))))
```

`search` shares the `first_at` specification and `lookup` helper with `insertion`. The latter exports `intern`, whose result exposes the `indexed` record. A client can call `intern` and construct an `indexed` value. It can inspect the formula used by `intern` to understand the promise. It cannot directly call `lookup` or apply `first_at` in its own contract.

Use stable opaque IDs with the [definition spelling](graph.md#what-gets-an-identity). Package IDs identify release histories. Module IDs are local to their package. Resolve the kind of each ID by field position. Labels are search hints. Every local definition belongs to exactly one module. Reject duplicate, absent, foreign or unassigned members. Keep definition IDs globally unique across the resolved snapshot, even for private definitions with identical bytes.

| Declaration | Who may refer to the member directly |
|---|---|
| Member only | Its own module |
| `share` | Every module in this package |
| Function with `(export name)` | This package and direct clients importing that ID |
| `expose` | The same audience for a standalone type or specification |
| Type reached through a public signature or exposed shape | The type is transparent and public at its owner. Follow nested shapes and all type arguments. |

`share` and `expose` are disjoint subsets of the module's members. Use `export` alone to publish a function. Reject a shared exported function. A type that becomes public through a signature receives public protection even if its module previously kept it private. Check authority for this expansion before accepting the new signature. A package cannot hide a type that its interface reveals. Report the derived public set, including any newly exposed shapes, on every interface change.

A function export name is unique **within its package**. The external source binding is the pair of package ID and export name. Direct calls still use definition IDs. Distinct packages can both export `lookup`. Select distinct [host bindings](foreign.md#binding-an-endpoint) if both are to be callable from outside the image. No export is linked as a public native symbol just because it exists.

### Which references need an import

For each literal reference in a definition, use its author's module and package. Check `use` entries, type occurrences, constructors, contracts, formulas, model and implementation bindings, forwarding and resume targets. Include unused bindings and dead arms. Apply the following rules before specialization.

1. Inside one module, use the ordinary resolution rules. Between modules in a package require shared or public access. Derive the module edges from these references. No module import list is needed.
2. Across packages, require a direct `need` on the owning package listing the exact public ID. Collect the distinct nonlocal IDs referenced in the package’s source definitions. They must equal the declared imports, grouped by owner. Reject a missing, extra, private or misattributed ID. Local `use` names still bind only in their own bodies.
3. Check an imported definition's own references where it was authored. A generic algorithm can call its private helper after specialization. A client cannot pass that helper as a behavior by copying its ID. Check supplied arguments at their written sites and the resulting bindings together.

Resolve the public type set from exported signatures, including operation signatures, effect messages and exposed specification signatures, and from standalone exposed types. Traverse declarations even below empty arrays. A referenced foreign type must already be public at its owner. Merely using it in another package cannot widen its visibility. A client can inspect a returned record or use an inferred value without spelling the type. Writing its ID explicitly requires a direct import from the owner.

Following a private formula for contract checking, or a private body for inlining, never makes it a legal source binding for a client. Carry the full [resolved specification](specifications.md#which-version-applies) and shape dependencies into the check. Visibility governs references. It provides no secrecy for distributed source.

Allow module cycles. Run the ordinary [recursion and termination checks](recursion.md#finding-a-group) on the definitions. Require an acyclic graph of package requirements for this first profile. Keep mutually dependent definitions in one package or move their shared interface to a third one. Acyclic package requirements alone cannot establish termination. A behavior argument from the caller can introduce an executable edge back into the caller's package.

## Requirements and releases

These records are driver inputs. Braces mean repetition. `Id` and `Name` use the existing source grammar. A `Digest` is `h` followed by 64 lowercase hex digits in this profile.

```text
Package = (package 0 Id (label Name) (requires { Need }) (modules Module { Module }))
Module  = (module Id (label Name) (members { Id }) (share { Id }) (expose { Id }))
Need    = (need Id Version Version (imports Id { Id }))
Version = (U32 U32 U32)
Release = (release 0 Id Version Digest)
Lock    = (lock 0 (root Id) (direct { Range }) (selected { Pin }))
Range   = (Id Version Version)
Pin     = (Id Version Digest)
```

Use three unsigned decimal components in the `u32` range, with no leading zeroes except `0`. Order versions numerically, comparing the first difference. A range includes the first version and excludes the second. Reserve the largest possible triple for use only as an exclusive upper bound. Require increasing endpoints and one `need` per direct dependency. The spelling `(need p (1 2 0) (2 0 0) (imports f))` in a focus response allows `1.10.0`, excludes `2.0.0` and binds `f` to package `p`. Expand handles before saving. The version says which releases to consider. No component, even a patch number, proves compatibility.

### What identifies the bytes

Canonicalize each package separately. Reject malformed and duplicate records, fields, set members and keys before sorting. Serialize the manifest as one ASCII list followed by LF, with [canonical spacing](graph.md#text-in-git) and fields in grammar order. Sort requirements and modules by ID and each member, sharing, exposure and import set by ID. Append exactly the canonical `(apace 0)` stream of that package, including its header and final LF. Preserve the order of parameters, fields, tags, bindings and expressions. This concatenation is the complete package object. The digest uses SHA-256 of those bytes.

A release binds one package ID and version to one such object. Keep the release record outside it. Moving a file or changing whitespace leaves the object unchanged. Moving a definition between modules, changing a requirement or renaming a label changes the object. Neither an installation path nor a resolved dependency's bytes belong to this digest.

Keep an independently authorized source of release records for each package ID. Policy can select a local inventory, a publisher or a mirror of accepted records. Check the right to publish, the ID in the object and the exact bytes. A matching digest alone provides no publisher identity. Conflicting contents for the same ID and version stop selection. Never silently retarget an existing release. Keep the expected records and applicable provenance evidence available for offline checks.

Treat directories, archives, caches and network locations as ways to obtain those bytes. Acquisition is a separate, authorized step. Bound unpacking and parsing, keep writes inside the designated store, reject ambiguous entries and escaping links, and make verified objects immutable. Read only the source and manifest. There are no installation scripts, executable build hooks, compiler plugins, implicit dependencies, load-time initializers or bundled native imports in this profile. A tool that generates source runs as a separately authorized build with recorded inputs and outputs.

### One root lock

Commit `apace.lock` with a packaged root. Record its ID, the direct requirements projected to their IDs and ranges, and **one exact pin for each reachable nonroot package**. Include indirect selections once. Sort both lists by package ID. Use the same canonical list and LF rules. Derive edges from the actual manifests. No mutable branch, path, version range or nested project lock can substitute for a selected pin.

The working root's own bytes stay out of its lock. A private body edit or an additional imported definition from an already selected dependency usually leaves the lock untouched. The resolved snapshot binds the root’s complete package object, the lock and every selected object.

For a portable bundle, write the root object followed by the canonical lock, then the selected objects in pin order. The manifest at the start of each object and the lock are distinct record kinds. Check record boundaries and require exact exhaustion. Retain the bundle for replay. Keep provenance and verification evidence alongside it.

The same package release can occur in two applications with different indirect selections. Evidence for one application must cover the actual bindings in the other before reuse.

Use one release per package ID in a snapshot. Two paths to the same package must agree on the same source, nominal types and formulas. Do not silently generate fresh IDs, prefer the nearest path or pick two versions for separate callers. To keep genuinely incompatible histories together, use a separately identified successor with fresh definition IDs and explicit conversions, or separate programs with a checked [exchange](foreign.md). This restriction trades flexibility for a single meaning of each ID.

## Checking a locked build

Ordinary check, test and build requests take the expected root and lock. They do no version search, network access or lock repair.

1. Read the pinned inputs coherently. Match the root and direct ranges. Reject duplicate pins, a pin for the root or a release that fails the project's origin rules. Report an unavailable required object by its exact pin. A different cached version cannot satisfy it.
2. Walk from the root, opening each selected object once. Check **every incoming edge**, including a second path to an already visited package. Require the selected version in each range and the selected ID in the dependency's manifest. Reject cycles, missing selections and unreachable pins. Distinguish a missing pin from a missing local copy of a pinned object.
3. Construct the definition ownership map and compute public surfaces from dependencies toward the root. Check all visibility and import rules, including the private definitions in unused modules. Validate the [complete graph](compiler.md#from-source-to-a-decision), including cross-package behavior bindings, cycles, contracts and implementation obligations. A package's own tests or previous acceptance cannot discharge a new binding.
4. Select closed roots for the requested artifact. Deployment inputs may name the root’s own authorized definitions and explicitly imported public entries. They cannot bypass visibility to select a dependency’s private helper. Follow the [environment rules](environments.md#resolving-a-build) to determine required code, slots, adapters and costs. A library can contain a writer while a build selecting only its pure reader needs no stream. Loading a dependency grants no runtime authority.
5. Record the resolved snapshot and provenance inputs alongside the ordinary build and evidence records. Keep the dependency inventory outside the executable. A package update can require fresh evidence even when the [image](apx.md#what-belongs-in-the-file) is byte-identical.

A missing object blocks reproduction. A mismatched object fails integrity checking. An undersized proof budget leaves the corresponding claim `unknown`. None authorizes a different selection. Bound the number and size of objects, definitions, edges and search steps independently of program [resource accounting](resources.md).

## Adding and updating dependencies

A resolution request has a root candidate, an optional old lock, a fixed finite inventory of eligible releases and an issued scope. Name requested versions explicitly for targeted upgrades. State which other pins may move, which packages may enter or leave and any origin or rollback restrictions. Project policy can grant a whole class of routine updates once. Advisory discovery can suggest releases without changing these inputs.

For a new import, select the package by ID from an authorized inventory. Locate the public definition and inspect its signature and required effects. Propose the source reference, direct range, import entry and resulting pins together. On removal, drop the ID only after the last direct reference disappears. Drop an empty requirement and recompute reachability. A package still needed on another path remains locked.

Use this deterministic depth-first search for a candidate.

1. Start with the root's direct requirements. Apply requested pins as constraints. They cannot introduce an otherwise unreachable dependency. Keep existing pins outside the permitted changes fixed.
2. Of the required packages still unassigned, choose the smallest ID. Intersect all known ranges on it. Try its current pin first when eligible, then eligible versions in descending numeric order. A fixed request admits only its requested choice.
3. For each choice, add its requirements, checking already selected packages again. On an empty intersection, a cycle, a contradicted pin or a forbidden graph change, undo the branch and try the next choice. At a complete assignment check reachability, requested changes and all removals. Keep the first solution. This preference gives reproducible results without promising a globally minimal update.
4. If no assignment exists, return the conflicting paths, requirements and fixed choices relative to this inventory. Distinguish exhaustion of a search budget or unavailable metadata from an exhaustive failure. Never skip a missing or corrupt release as if it had an incompatible version.
5. Run ordinary locked checks and the [change decision](changes.md#from-focus-to-acceptance) on the proposed result. A version solution can still fail verification. Report that candidate and its witness. Trying another permitted candidate is a separate proposal. Never hide a failed check by quietly changing the lock.

Publish the source, manifest and lock atomically. Compare membership and visibility by definition ID, ranges and pins by package ID, and imports by owner and definition ID. Independent private additions to one module can merge under the [ordinary base checks](changes.md#concurrent-edits). Compare the current head again at publication. Two agents can edit disjoint modules while changing a shared dependency. Recompute the combined graph. A divergent edit to the same pin or changed starting premise gives `conflict`. Never splice two selected lists or choose a winner by timestamp.

For local development, a workspace can supply an exact copy of a pinned object. To try unpublished edits, explicitly substitute a frozen draft object for a named package and record the base pin and new contents in the draft. Recompute the closure and check all clients. Keep the accepted lock intact. A draft cannot fulfill a release pin. To distribute the change, publish an authorized immutable release and check its adoption. Independent forks take fresh identities.

## What an update must preserve

Distinguish publishing a library from adopting it in another project.

- **Publish.** Protect every export owned by the package under its [issued rule](changes.md#choosing-a-rule), including generic families, binding laws, reachable shapes and formulas. Every exposed type keeps its identity and shape. An exposed specification keeps its signature and results for every typed input and admissible model. Use explicit interface decisions for public additions and retirements. Preserve the original binding for existing clients during a compatible migration. A version increase grants no exception.
- **Adopt.** The task permits a change of external inputs. It gives no write access to the upstream sources. Match each imported ID to the same owner and kind. Preserve the interfaces of continuing imports. Require explicit scope for changing imports or migrating to new IDs. Revalidate the root's protected exports, any separately protected dependencies, selected foreign interfaces, effects and budgets against the two actual closures. A consumer can demand stronger preservation than the publisher. An upstream verdict cannot authorize a change to a downstream answer.
- **Activate.** A new lock affects future builds. Pending work retains its original snapshot and provider bindings. Follow the [handover rules](concurrency.md#cancellation-and-upgrades) even if the only change is an indirect dependency.

Freeze membership when deriving [write scope](changes.md#scope-and-intent). Moving a definition cannot make it editable. Treat membership, visibility, requirements and pin changes as distinct writes. A grant to create a private helper can include its membership entry. A grant to use an existing public dependency can cover the corresponding import edit. Derive these mechanical edits together with the body change. Keep changes of ownership, public promises, trust and authority explicit.

For an agent, return the shortest relevant dependency paths, old and proposed pins, changed interfaces and behavior, affected checks and any new authority or cost. Group failures that share one cause. An agent can repair clients or try a different authorized plan within scope without a prompt per dependency. Retain the [evidence dependencies](verification.md#incremental-checking) that actually mattered. A label edit changes the package bytes. It need not invalidate an arithmetic proof. A change in a transitive formula can invalidate a contract whose text stayed identical.

Start with local manifests and offline locked builds. Add explicit resolution and update reports against a local inventory before supporting remote distribution. Keep the [bootstrap profile](bootstrap-profile.md) and revision B inputs unchanged.
