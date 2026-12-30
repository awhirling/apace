# Apace 0 · Program graph

Design draft for the general language. The [bootstrap compiler](../compiler/readme.md) supports a smaller source profile.

**Give every definition a stable identity. Let an agent replace one part of it. Check the program that would result.**

Consider an agent replacing a private function called `advance`. Its callers need to know what inputs it accepts and what it promises to return. An agent changing the algorithm can leave those promises alone. An agent strengthening a precondition has to account for every caller, including callers added while it was working.

The [worked examples](graph-examples.md) specify a small program, two conflicting edits and a loop that checks Apace's own source format. The [execution semantics](execution.md) define the result of one invocation. The [change model](changes.md) defines how to compare revisions and decide whether to accept an edit.

## What gets an identity

Give each function, [type](types.md#giving-a-type-an-identity) and [specification](specifications.md#reusable-definitions) one ID at creation. Keep its definition kind fixed. Address any of its parts by the pair `(ID, part)`. Every definition has a label. Functions also have an export, contract and body. Types have a shape. Specifications have a signature and formula.

| Part | Meaning | Consequence of an edit |
|---|---|---|
| `label` | A hint for search, diagnostics and generated context | Refresh displays and search results |
| `export` | An optional external name | Check the public interface and any affected links |
| `contract` | Type and behavior parameters, laws, ordered inputs, result type, optional effect slots, requirements and guarantees | Recheck the implementation and affected uses |
| `body` | Explicit references and a structured expression | Check the new implementation and refresh dependent code |
| `shape` | Ordered record fields or variant tags with their types | Recheck uses, reachable signatures, evidence and layouts |
| `signature` | Type, model and value parameters and result type of a specification | Recheck its formula and applications |
| `formula` | A reusable specification expression | Check totality and all affected promises and proofs |

An ID is an opaque 128-bit value, printed as `@` followed by 32 lowercase hexadecimal digits. Tools generate fresh IDs locally, so agents can create definitions on separate branches without reserving numbers. Reject duplicates. Moving or renaming a definition preserves its ID. Copying it for independent use creates a fresh one. Never recycle a deleted ID. The width is a proposal to test against checkout size and agent context cost.

The **label** can change freely. Two definitions can share one. An **export** has a separate name unique within its [package](packages.md#membership-and-visibility). Renaming a label leaves the export alone.

A [generic definition](generics.md#declaring-and-using-parameters) binds ordinary type parameters in its `shape`, `contract` or `signature`. A reference records the target ID and its ordered type arguments. Check cycles on IDs before expanding applications. Each concrete instance is derived work. The agent edits the shared definition by ID and part.

A [behavior binding](behavior.md#source-forms) adds an ordered list of implementation and specification references to the target. A forwarded binding refers to an enclosing parameter by position. [Follow these edges](behavior.md#graph-execution-and-builds) when checking cycles and answering caller queries.

Within a body, a short local binding names a target ID. Here `step` names the private helper.

```lisp
(body
  (use step @5437a6b4c7da4297a4812cd11e503825)
  (call step size sent count))
```

The binding travels with the body. Move the definition to a different file and that call still resolves to the same helper. Changing the helper's label from `advance` to `next_offset` leaves the caller untouched. If the target disappears, report the missing ID. Substituting a similarly named function could silently alter behavior.

## What lives in the graph

There are three representations with different lifetimes.

1. **Source.** A snapshot maps each ID to its kind and complete set of parts. Each body owns its local bindings. Type references and specification applications name IDs directly.
2. **Local execution.** The compiler resolves names and types inside one body. It can number values and blocks densely and discard those numbers on replacement. A branch evaluates exactly one arm. A loop carries explicit values from one iteration to the next. Track [ownership and loans](memory.md#checking-a-body) along those same paths.
3. **Derived work.** The compiler records which inputs each check, query and generated object used. It can rebuild this information from the source and build settings. An agent cannot make a check pass by editing a dependency list.

A source reference says *which definition*. A particular check records *which parts mattered*. For example, a caller's proof may use the helper's contract while its optimized machine code also uses the helper's inlined body.

Here is the graph for the [write example](graph-examples.md#planning-a-write), using labels in place of IDs for display. Each row starts at the node that needs something and points to its inputs.

```text
plan_write.body     ──calls via step──▶ advance

check(plan_write)   ──reads───────────▶ plan_write.contract
                    ├─reads───────────▶ plan_write.body
                    └─reads───────────▶ advance.contract

check(advance)      ──reads───────────▶ advance.contract
                    └─reads───────────▶ advance.body
```

Only the first edge comes from the authored call. Derive the other edges while checking. A reverse index of these edges answers which work may be affected by an edit. If a future checker looks inside a helper to justify a caller, record that extra dependency too.

Determine [recursive groups](recursion.md#finding-a-group) on the combined snapshot. Only explicitly marked direct calls between pure members can form a cycle. Check termination for the group together. The [effects extension](effects.md#declaring-a-turn) adds forwarding and resume edges to the same graph. A capability slot names a required interface. The live resource binding stays outside the source snapshot.

Track `apply` and `reapply` in a separate specification graph. Only `reapply` inside named formulas may form a recursive group. Following a contract may reach several layers of formulas. Track the [resolved definitions](specifications.md#which-version-applies) so a change can reach every affected contract even when no executable call changed.

The [deployment plan](concurrency.md#service-instances) connects instances through typed inboxes. A message to another instance creates work for a later dispatch. It creates no synchronous call edge. Check cyclic message routes for progress separately from termination of individual calls.

## Identity, revisions and snapshots

An identity answers “which definition?” A revision answers “which contents?” A snapshot selects the contents for all definitions together. Ordinary calls resolve within that snapshot. Pinning every call to an earlier revision would require editing callers just to adopt an implementation fix.

Define part equality by exact canonical contents, including local spellings. A revision of a definition is the tuple of its part contents. Two branches can edit the same definition without coordinating a global counter. Restoring identical contents permits reuse when the other inputs match. Edit history belongs in version control.

**A revision of a body alone cannot identify the running program.** The same body may call a different revision of a helper in another snapshot. Keep the full source snapshot and build inputs for a release. A future migration can explicitly name the old and new snapshots. Accepting an edit grants no permission to switch a running component.

## Text in Git

A standalone program or one package supplies an explicit set of source files. Every file begins with `(apace 0)` and contains complete function, type or specification definitions. A definition occurs once. File locations and declaration order carry no binding information.

Use ASCII atoms and parenthesized lists. Separate adjacent atoms with whitespace. Allow spaces, tabs, CR and LF between tokens. Use lowercase identifiers matching `[a-z_][a-z0-9_]*`, [decimal integers](types.md#integers-and-bits) and the ID form above. Reserve the original built-in names and `result`. Additional type and operator names are contextual. There are no comments, strings or escapes in these fixtures.

For comparison or interchange, serialize each list with a single space between children and no padding inside the parentheses. Emit one version header followed by all definitions in ascending ID order across all kinds, each terminated by LF. Keep fields in the order shown in the examples. Keep ordered lists, including arguments and bindings, in source order. Reject malformed or duplicate fields. A pretty layout or a different grouping of definitions in files must reconstruct the same canonical snapshot.

For a [packaged program](packages.md#one-root-lock), apply this serialization to each package separately. Retain module membership, import permissions and the root lock with the resolved snapshot. Flattening to a single definition stream loses these facts.

This is a definition of equality. An edit to one function should not require writing the whole canonical stream. Store readable files in Git, index IDs to file ranges locally and rebuild the index whenever it is unavailable or inconsistent.

## What an agent receives

A focus request identifies an issued task version and a target. Return the base snapshot, mode, relevant write permissions, protected boundaries, [effective rules and observers](changes.md#choosing-a-rule), intended differences and outstanding decisions. For a body edit, include the contract, current body, contracts of direct callees and any failing checks. For an [ownership error](memory-examples.md#ownership-diagnostics), include the earlier move or active loan and the conflicting use. Expand other definitions on request. The two functions in the write example have identical contracts. The compiler can send that contract once and refer to it twice.

Use short handles in this exchange. A focus response binds each handle to an exact ID for the lifetime of that request. Include relevant type shapes and shared formulas once. Expand handles to IDs in change targets, `use` entries, types, constructors and `apply` targets before comparing or saving any part. A stale or unknown handle requires a new binding. Never recover one by looking up a label.

The smallest write replaces one whole part. An agent can refer to a smaller expression by a path within a particular body revision. A tool may turn that into a whole-body replacement after checking that revision. This keeps ephemeral expression numbers out of source and out of concurrent edits.

A proposal names the task's base snapshot and groups all part replacements, permitted private additions or removals and [authorized interface changes](changes.md#interface-evolution) together. The [task](changes.md#scope-and-intent) can cover a whole area or a single part. Seeing a dependency in focus grants no permission to edit it. Incomplete programs can remain drafts.

## How a proposal becomes an accepted snapshot

Follow the [acceptance procedure](changes.md#from-focus-to-acceptance). Resolve edits against their base, build a candidate on the current head and compare the candidate with that head. The checker must establish both the candidate's validity and the task's rules about what may change. This applies to candidates reconstructed from Git merges as well.

## What to cache

The [verification model](verification.md#incremental-checking) defines when a checked claim can be reused. Start by tracking these inputs.

| Work | Inputs to track initially |
|---|---|
| Check a body against its contract | Own contract and body, direct callee contracts including ownership modes, referenced shapes and formulas, language and checker rules |
| Check a specification | Own signature and formula, reachable specification definitions, types and language rules |
| Resolve a [package reference](packages.md#which-references-need-an-import) | Referring module, definition owner, sharing or public exposure, direct import, selected package and applicable shape dependencies |
| Resolve a signature | Parameter positions, ordered type arguments, types and modes, reachable shape parts and protocol versions |
| Bind a behavior | Operation signatures, resolved implementation contracts, models, required laws, forwarding paths and possible call targets |
| Check a turn | Slot mapping, protocol definitions, preparation, forwarded contracts and resume requirements and guarantees |
| Check a service instance | Turn and commit contracts, state invariant, message routes, capacity, scheduler policy and required bounds |
| Check a recursive group | Membership, internal calls and substitutions, path facts, contracts, formulas, chosen ranks and proofs of descent |
| Check a [resource budget](resources.md#a-checkable-budget) | Issued scope, domain, model, metric and limit, relevant bodies, checks, resolved providers, path and overlap assumptions |
| Bind a [foreign endpoint](foreign.md#binding-an-endpoint) | Closed reference or route, reachable shapes, protocol and limits, encoding, transport, selected native signatures and provider obligations |
| Check a native storage budget | Target layout, live ranges, copies, call frames, callee costs and applicable limits |
| Compare two revisions | Task rules, protected bindings, preservation policies, observers, authorized cases, both sides and the evidence dependencies |
| Answer “who calls this function?” | Current set of incoming calls, including an empty set |
| Generate an object | Definition ID, resolved type arguments and behavior bindings, body, relevant calling conventions, target, compiler settings and every other fact used for optimization |
| Assemble a release | Selected roots, reachable objects, public names, build settings and required checks |

Every reachable callee must also have a successful implementation check. Reusing a caller's reasoning cannot excuse a failed helper. Recheck graph-wide rules such as cycles even when local checks are reusable. A cached query about *all* callers must notice additions, including a first caller.

Begin with whole parts. Track individual contract clauses only if measurements justify the added complexity. For the first compiler, use compact local indexes into arrays for hot lookups. Persistent IDs need no place in ordinary arithmetic or direct calls at runtime.

## How to judge the design

The first implementation should reach identical decisions with empty and warm caches on the [example cases](graph-examples.md#acceptance-cases). Report which claims were reused and why each remaining check ran. Count the bytes of source and context an agent needs for one change, the storage retained after repeated edits and the time to a completed answer. The working target is 95 of 100 representative warm private edits within 100 ms on a declared machine. A pending check misses the target.

Keep the first translator in the [subset it accepts](bootstrap.md#the-translator-subset). The [reader and emitter examples](execution-examples.md) test the operations needed to translate bounded inputs. The [compiler architecture](compiler.md) leaves indexing, concurrent editing and evidence reuse to later Apace programs.
