# Apace 0 · Changes

Design draft for the [program graph](graph.md). The [change cases](change-examples.md) cover ordinary tasks and repairs. The [preservation cases](preservation-examples.md) compare three policies on the same edits and show how a draft becomes an authorized change.

**A clear request should be enough to finish an ordinary task.** If the user asks for exact-fit writes to succeed, that one instruction can cover the public promise, the implementation and every affected private helper. Aim for zero further interruptions.

Check two things independently. Does the new program meet its contracts? Did it change only what the task permits? An agent can revise a contract and its implementation together. Their agreement alone cannot answer the second question.

## Three records

| Record | Who controls it | Contents |
|---|---|---|
| Task | The person or policy commissioning the work (the issuer) | Original request, base snapshot, mode, scope, preservation rules, intended differences and required evidence |
| Proposal | The implementation author | One set of part replacements, creations and removals against the issued task |
| Decision | The checker and acceptance policy | Task version, applicable rules, snapshots compared, established differences, coverage, evidence, authorizations and outcome |

Keep these records separate from source definitions. An ordinary source checkout still describes a complete program. Replaying a change decision also needs the task, the snapshots it refers to, the applicable rules and the review record.

## From request to task

Keep the original request and any clarifications. A person, tool or agent can translate them into checkable cases before implementation. The issuer can delegate this work under standing project rules. Record which instruction or rule authorizes each exception. A clear request covered by those rules needs no confirmation. The user never needs to write a task form.

Only the issuer or its delegate can issue a task. The implementation author may suggest cases but cannot grant itself an exception, change the reference snapshot or approve its own proposal. Bind every submission to the issued version through the task context. Task names in the examples stand for a particular version.

If the author discovers a missing case, it can propose an amendment and continue independent work. The issuer or a separate delegated reviewer checks the amendment against the original request and project rules. Issue a new task version for an agreed change and recheck the proposal.

If multiple outcomes still fit the request and project rules, ask only about choices that affect users. Collect outstanding choices in one round where possible. Show the consequence of each option with an example. Record the answers once for the task. Leave choices of helper, representation and algorithm to the author.

An independent agent can help interpret a request and still misunderstand it. Verification establishes the recorded cases. Keep the issued task and decisions available so anyone can build, check and replay the comparison without running an AI model.

### Project policy and modes

The project defines editable areas, protected boundaries, mandatory invariants and any decisions reserved for review. The issuer selects a mode within that policy. The proposal cannot change these rules.

| Mode | Rule |
|---|---|
| Vibe | Work in an isolated draft. Ask for a [behavioral diff](#verified-behavioral-diffs) at any point. Promotion requires a publishing task and fresh validation against the current head. |
| **Develop** (default) | Accept verified work within the requested outcome. The issuer can derive cases for affected boundaries under standing rules. |
| Maintain | Preserve every protected boundary unless the request or an existing grant explicitly names the behavior to change at that boundary. |
| Strict | Require explicit review of changes to protected contracts, including equivalent rewrites. Present them together in one review. |

All publishing modes require the same program checks. Project rules may reserve additional changes for review or forbid them entirely. A review cannot waive an invariant. For example, a system could protect exclusive ownership and pending work while reserving new capabilities and irreversible migrations for review. None of these modes supplies [runtime authority](effects.md#three-separate-decisions).

### Scope and intent

**Write scope** controls which definitions and parts the author can edit. **Intent** describes what must change and what must stay the same at observable boundaries. Permission to edit a part grants no exception to a preservation rule.

An ordinary task can cover a whole project-defined area.

```lisp
(task simplify_planning
  (base s0)
  (mode develop)
  (within write_planning)
  (preserve exports))
```

At issuance, resolve `write_planning` to the allowed IDs and parts at the base, excluding read-only parts. Here it covers the body of `plan_write` and its private helper `advance`. The area permits creating and removing private helpers. A new reference or caller never expands write access. Focus can return just the relevant slice of this scope.

By default the author can redesign private interfaces, change contracts, strengthen guarantees, split helpers or remove them together within the area. Validate every affected caller, including callers outside the area. A caller outside the area must keep working without an edit. These private edits need no individual approval.

An issuer can also restrict a task to specific parts.

```lisp
(task remove_guard
  (base s0)
  (mode develop)
  (write caller body)
  (preserve exports))
```

Here `caller` stands for the stable ID of `plan_write`. Each `write` lists one target and the parts the author may replace. This task rejects a contract edit at submission. Both tasks use the same [proposal form](graph-examples.md#two-edits-against-the-same-snapshot).

Protect every export owned by the project and any private boundary named by the project or task, such as `(preserve helper)`. A protected private function follows the same preservation rules as an export, even inside an editable area. Changing a shared dependency can affect several boundaries whose own records remain identical. Check each against its own rule.

For a [package update](packages.md#what-an-update-must-preserve), include the old and proposed dependency selections in the comparison. Check unchanged callers too. A grant to adopt a release gives no permission to rewrite a dependency or weaken a protected result.

The initial snapshot establishes the public interface after validation and review. It has no predecessor to compare. Subsequent edits keep each protected binding, ID, ordered input types and output type, including [which buffers are borrowed and returned](memory.md#private-calls-and-contracts). Check [explicit interface changes](#interface-evolution) before comparing values. An ordinary body or contract grant cannot add, remove or rebind an export.

For a [generic boundary](generics.md#changes-and-reuse), compare the complete family of type arguments and inputs. Preserve the parameter binding positions and compare the resolved types under those bindings. A finite list of current callers cannot limit this protection. For [behavior parameters](behavior.md#changes-and-reuse), preserve the operation signatures and joint laws. Compare the algorithm at the same lawful models and each concrete caller at its actual bindings in the two snapshots.

Include every [reachable type shape](types.md#changing-a-type) in a signature, including message types in slots. Check these even when all contract text is unchanged. Bind the shapes used by issued contracts, cases and observers at issuance. A changed premise on rebase gives `conflict`. A candidate cannot redefine the types of an issued comparison.

Treat a contract as including its [resolved specification definitions](specifications.md#which-version-applies) for preservation, review and starting assumptions. Compare the two meanings even when the same ID names different formulas. Editing a shared formula needs write scope on it. Check the effect on all protected uses. Strict includes these indirect rewrites in its one review.

## What preservation means

For a protected pure function in a snapshot `S`, define three things.

| Symbol | Meaning |
|---|---|
| `D_S` | All well-typed inputs satisfying the precondition |
| `A_S(x)` | All result values the postcondition permits for input `x` |
| `F_S(x)` | The value the implementation actually returns for input `x` |

The precondition must be defined for every typed input. For every admitted input the postcondition must be defined for every typed result. The body must return a value in the allowed set. Any reachable [execution fault](execution.md#what-a-call-means) fails validation. An empty input domain also blocks acceptance in this subset.

A function returning `none` on a valid input has made an observable choice. Removing that input from its domain withdraws the promise to handle it at all.

Let `H` be the current accepted head and `C` the candidate. Compare them on every typed input outside the [issued cases](#intentional-changes) for that boundary. First check membership in each domain. Compare guarantees and actual results only on common inputs. Never invoke a function outside its domain.

| Rule | Domain | Allowed results on common inputs | Actual result on common inputs |
|---|---|---|---|
| `exact` | Same | Same | Same |
| `contract` | Retain every old input | May narrow, never widen | Any value satisfying the new guarantee |
| `observable` | Same | May narrow while retaining exactly the same observable choices | Same observation |

**Exact is the fallback.** All three rules require a valid candidate. Outside authorized cases, every previously admitted input stays admitted and every candidate answer allowed on an old input must have been allowed before. A newly permitted refusal can violate all three even if the implementation never refuses.

**Contract** gives the author the freedom explicitly left by the guarantee. If the project selects this rule it also permits domain extensions. Record any established extension or strengthening. A task that *requires* an extension still has to check the requested inputs and outcomes. When a guarantee allows `none` on a successful lookup, this policy alone allows a new implementation to miss every time.

**Observable** adds a fixed expression `O(x, result)` defining what clients may rely on across revisions. Write `O_x(A)` for the set of distinct observations of the values in `A`. For every common input require all three conditions.

```text
A_C(x) ⊆ A_H(x)
O_x(A_C(x)) = O_x(A_H(x))
O(x, F_C(x)) = O(x, F_H(x))
```

For example, a lookup may choose either of two matching positions while preserving whether it found a match. Returning an unrelated position still violates the guarantee. Removing the last permitted miss changes the observable promise even if both bodies always succeed. Returning the full result as the observation recovers `exact`.

### Choosing a rule

The project assigns a rule to a stable ID when it establishes the boundary. Existing boundaries without a declaration use `exact`. Each issued task records the effective rules and their versions. `(preserve exports)` selects the project rules for all exports of the project itself. An imported name alone creates no re-export. `(preserve helper)` does the same for that private ID. The [policy examples](preservation-examples.md#one-lookup-three-policies) show explicit declarations.

For a lookup, choose `exact` when callers depend on which duplicate wins. Choose `observable` when they depend on finding a match and can accept any matching position. Choose `contract` when the written guarantee alone covers everything they need. A project makes this decision once for that boundary. Routine edits inherit it.

The issuer may add stronger requirements. Apply all applicable constraints together. Exact takes precedence. Combine multiple observers on one ID into a single ordered tuple so the checker also preserves [which observations are possible together](preservation-examples.md#combined-observations). A more permissive declaration cannot cancel another protection. Changing a standing rule or observer requires a separately authorized policy revision. It cannot justify the edit that proposed it. An implementation author cannot pick a weaker comparison after seeing a failure.

Use [specification expressions](specifications.md#which-version-applies) over base inputs bound by position and `result`. An observer must be pure, return an ordinary value of a fixed type and be defined for every typed input and typed result. Evaluate the **same** version, including all pinned formulas, on both sides. It cannot call candidate code. Include every field clients rely on. Ignored fields can still be read by callers. Recheck downstream boundaries even if this observation agrees.

These three choices apply to pure functions with ordinary inputs and results. Keep exact rules for protected ownership interfaces, [turns](effects.md#comparing-revisions) and [service histories](concurrency.md#reproduction-and-change-checking). A projection cannot hide an external request, pending work, a grant or a resource transfer. Required invariants and performance budgets apply under every policy. Modes control who may authorize a change. Switching modes never weakens preservation.

For the compiler itself, [repeated builds with fixed inputs](bootstrap.md#rebuilding-from-the-seed) still require identical bytes. Across compiler revisions a policy may allow different instruction sequences. Comparing only success status or image length cannot prove that the emitted programs behave alike. Keep the target's equivalence and conformance requirements separate.

## Intentional changes

Describe exceptions by input. Labels such as “optimization” or “bug fix” have no authority. For a protected pure function the issuer can supply two kinds of case.

| Case | Before | Required afterwards |
|---|---|---|
| `extend` | The selected input was outside the domain | Admit it and guarantee the specified outcome |
| `replace` | The selected input was already admitted | Keep it admitted and guarantee the specified outcome |

Each case names the function, a `when` predicate and one outcome clause. Bind input names to positions in the base signature. Use only those inputs, constants, pure operations of the fixed language version and specification definitions pinned at issuance. A task cannot call a candidate helper to decide whether the candidate is correct.

Evaluate `when` over the full typed input space. On the selected inputs the clause replaces the ordinary comparison for that boundary. It must be defined wherever used.

- `(expect value)` requires the new contract to permit exactly that value and the body to return it.
- `(expect_where predicate)` additionally binds `result`. On each selected input the predicate must be defined on every typed result. Require the new allowed set to equal the nonempty set it describes. The body may choose any member. This grants freedom across the whole selected set. Use it only when the issuer intends that freedom.

For each protected function, reject overlapping cases, empty selections and a `replace` that makes no promised or actual difference anywhere in its selection. Require at least one concrete witness per case. A witness demonstrates that a case matters. Checking all of it is a separate obligation. Everywhere outside the specified cases, preservation still applies.

The issuer must authorize any weakening or observable change inside the case. Several permitted values still mean one deterministic result for a given implementation and input. Removing inputs from a retained public function is unsupported. Use a versioned replacement when clients need a different domain.

### Changing an external request

For an existing [turn](effects.md#declaring-a-turn), `replace_turn` selects admitted inputs with `when`. Specify one exact normalized `request` and the expected result for each legal `reply`, or specify `(quiet)` and a single result. Bind the input and slot names at the base. Only `expect` for an external request can use `reply`. Require the new contract to allow precisely that interaction on the selection and verify the implementation against it. Preserve everything else, including the slot declarations. The [write-size example](effect-examples.md#changing-the-write-size) shows a case that changes externally visible behavior even though the final stream can be identical.

Apply the same nonempty, disjointness and witness requirements as for `replace`. Bind the case to the starting interface, protocol definitions, guarantees and actual interactions for the selected inputs. If these facts change between base and head, return `conflict`. An ordinary result change cannot grant access to a new resource.

For a [concurrent service](concurrency.md#reproduction-and-change-checking), also compare admission, ordering, unfinished work and required progress. Changing an inbox capacity can change which senders receive `full` even if every function is unchanged. Include the deployment plan in the comparison. A new worker count is an implementation choice when all protected behavior and budgets still hold.

## Verified behavioral diffs

An agent can start in Vibe, make the edit and ask what changed. Compare a fixed reference and draft, normally the current head and the proposed snapshot. Report the effective policy and affected callers. Separate what changed from whether the task permits it. A difference can be intentional, permitted already or forbidden.

For each pure boundary use these comparisons. Here `H` is the reference and `C` is the draft.

| Finding | What the checker establishes |
|---|---|
| Gained or lost inputs | `D_C ∖ D_H` or `D_H ∖ D_C` |
| Added or removed permissions | On common inputs, pairs `(x, y)` where `y` is permitted on only one side, with the direction recorded |
| Changed answers | Common inputs with unequal actual results, with both values |
| Changed observations | The same permission and answer comparisons after the complete projection |

For a gained or lost input describe the guarantee and outcome on the admitting side. Show interface changes separately. For turns compare requests before replies. A failing draft gets diagnostics for invalid calls and faults. Never count a fault as a changed return value.

Mark coverage per finding. A **complete** finding proves that its description includes every difference of that kind and contains no spurious one. A proved empty set means unchanged. A **partial** finding gives only checked witnesses and records the remaining scope. **Unknown** gives no conclusion. The checker can derive regions from guards, verify a proposed predicate in both directions or enumerate a finite space. A sample cannot justify “only these inputs changed.”

Request the detail needed for the decision. A `contract` check can succeed without comparing every actual result. Mark omitted comparisons `not_requested`. An unresolved optional comparison cannot block an otherwise complete task. It cannot support a claim of exact preservation either.

### Promoting a draft

1. The issuer first checks whether standing rules and the original request cover the verified differences. If so, use them. Group new decisions by user-visible outcome. A Vibe report by itself never changes the head.
2. Issue a publishing task. Use ordinary `extend` and `replace` clauses for independently expressible outcomes. For a pure boundary the issuer may instead adopt a complete verified difference with `(adopt target report)`. Show precisely which inputs, promises and answers the report covers. A witness, an incomplete diff or a proposal's own summary cannot serve as the report.
3. For `adopt`, bind the reference and reviewed draft, target ID and interface, effective policy, observers, versions and evidence. Require two valid snapshots, an unchanged interface at that boundary, no lost inputs and full coverage of domains, permissions and answers. Derive the selection as the union of gained inputs and inputs with changed permissions or answers. Require a nonempty selection. Reject overlaps with other cases for that ID.
4. Reconstruct the candidate against the current head and run the normal checks. On selected inputs require admission and exact agreement with the reviewed draft on both allowed and actual results. Apply the ordinary rules everywhere else. A new implementation can reuse the authorization if it proves the same approved outcome. A broader exception needs new authority. A mandatory proof gap returns `unknown` even after review.

The [repair example](preservation-examples.md#from-vibe-to-a-verified-repair) shows how a developer can approve a behavior in one decision. Keep `adopt` limited to pure ordinary values. Use `replace_turn` for an intended interaction change.

## Interface evolution

Preservation compares like interfaces. Give a new signature a fresh ID and public name. Existing consumers keep their current binding while they migrate. In this revision the following operations cover pure exports with ordinary values.

- `(add_export id name contract rule)` reserves one fresh ID and unused public name with an issuer-supplied signature, full contract and preservation rule. Bind any new type IDs and their shapes with the reservation. Require matching creations, validate the implementation and include the new boundary in the decision. A fresh ID has no predecessor. Every existing protection still applies. New boundaries default to `exact` if the rule is omitted.
- For a compatible migration, keep the old export as a wrapper or independent implementation. Check it against its own previous behavior even if its body now calls the new version. A wrapper that drops an old input or changes a protected result fails.
- `(retire_export id name)` explicitly authorizes a **breaking** removal of that binding. Keep the definition private for this step. Match the starting interface and contract, check all remaining uses, preserve any independent private protection and record the affected consumers and migration obligations. Require a separate retirement decision under project policy. Where compatibility with existing clients is required, keep the old binding until that obligation is discharged. An empty internal caller list cannot establish that external clients have migrated.

Both operations require explicit write scope. Strict review includes each added or retired contract. Reject an unlisted interface difference, rebinding a name to another ID, reusing a retired identity or changing a protected signature in place. Retain the old name and ID in the decision history so a later addition cannot silently rebind the name. A per-input exception cannot change a binding. Compare additions and retirements against both base and head. A conflicting reservation, changed starting binding or stale migration premise gives `conflict`. Neither operation migrates live state or cancels accepted work.

Check [foreign bindings](foreign.md#evidence-and-evolution) under their own issued commitments. An unchanged export signature can still break callers through a different encoding, status or lifetime rule.

## From focus to acceptance

1. **Focus.** Supply the issued task, effective permissions, selected parts, relevant contracts, preservation rules and observers, previous failures and outstanding decisions in one response. Bind compact handles to exact IDs in the base snapshot `B`. Let the agent request further context.
2. **Resolve.** Check the task version and base. Expand handles before comparing parts or checking scope. Reject unknown handles, duplicate writes and out-of-scope writes, even redundant ones. Apply the conflict rules below. If no writes remain, return `unchanged` without claiming an improvement.
3. **Construct.** Apply the remaining writes together to `H` to obtain `C`. Resolve references, public bindings, types and cycles again. Derive protected boundaries and affected work from both graphs and current policy. Include new callers, deleted edges, new protections and unchanged exports that reach an edited helper.
4. **Validate.** Check the resulting program, including ownership on every path, call preconditions and all [permitted adapter replies](effects.md#checking-without-live-access). Check the starting assumptions for intentional differences. Compare `H` with `C` under the task. Verify all mandatory invariants and evidence requirements.
5. **Apply policy.** Once checks pass, match the established differences against existing authorizations. If any required reviews remain, present them together. Show the scope of each finding, with witnesses and call paths where available. Skip this interaction when the task already covers the decision.
6. **Accept.** Publish the whole candidate atomically only if the task, policy, permissions and required decisions still apply and the head is still `H`. If the head moved, repeat from resolution. Refresh stale authority before retrying. Failure leaves the accepted snapshot untouched.

### Which decisions carry forward

Present related choices together, then record each independent answer with the task and the facts it depends on. If two changes were approved only together, keep that condition. A declined choice also stands. The author must revise the proposal or report the blocked objective without asking the same question again.

For an intended behavior change, record the protected ID, starting assumptions, selected inputs, required outcome, effective preservation policy, observers and applicable authorization rule. Bind any adopted report or interface decision as well. For a Strict contract review, also bind the exact old and new contract parts and the formulas they depend on. A task amendment or policy update requires checking which decisions still apply. Never reuse revoked authority.

Changing an implementation, fixing a failed check or rebasing over an unrelated rename can require fresh evidence without changing anyone's decision. Recheck the affected claims. If a choice really changes, present only the unresolved differences. An approval for one outcome cannot authorize a broader one.

### Concurrent edits

For each `set`, skip the write if its proposed value already equals the current part. Otherwise the current part must match its value at `B`. A missing target or divergent value produces a conflict. Never choose a winner by timestamp.

An area can grant private creation and deletion once for the task. Create a definition with all its parts together, including the signature and formula for a specification. Use a fresh ID. Reject a collision, change of definition kind or reuse of a deleted ID. Delete only an unprotected private definition in scope that has not changed since `B`. Validate remaining references after applying the entire proposal.

An exception is permission to change a particular starting behavior. For each `extend`, `replace` or `adopt`, require the protected binding and contract at `H` to match those at `B`. For previously admitted selected inputs, require identical actual results at `B` and `H`. An adopted report's reference must agree with these same starting facts. A stale effective rule, observer or starting fact gives `conflict`. An unrelated change may survive. This is why the task refers to `B` while the actual preservation check compares `H` with `C`.

For a merge or direct file edit, derive the actual part replacements from the snapshots and require the same task and checks for acceptance. Editing a file is always possible. Publishing it as checked work requires this decision.

### Decisions an agent can act on

Clarifying intent happens while defining or amending the task. A Vibe proposal stays a draft and can receive diagnostics without requesting approval. For a publishing task, return one of these outcomes.

| Outcome | Meaning and next action |
|---|---|
| `accepted` | Record the new head and the evidence used. |
| `unchanged` | No new revision was needed. Report any unmet task objective. |
| `conflict` | The task, base, target or starting behavior is stale. Refresh context and retry. |
| `rejected` | A definite violation exists. Return the failed rule and a witness if available. Repair the proposal within scope. |
| `unknown` | A required claim remains unresolved. Try different evidence or a simpler implementation. |
| `review` | Checks passed and policy requires a decision still missing. Route the outstanding choices together to the designated reviewer. |

Report individual findings even when several apply. A definite failure takes precedence over an unresolved claim. Neither can become a review request to bypass a check. Only `accepted` advances the head.

## Evidence and speed

The [verification model](verification.md) defines how the checker derives claims, checks evidence and reports what remains unresolved. The [verification cases](verification-examples.md) exercise the difference between a failed proof and a failed requirement.

Record each claim with its protected ID, comparison rule, relevant contents on both sides, dependencies, checker version, assumptions, method and covered domain. Keep snapshot identities on the decision. Reuse a claim across snapshots only when all the facts it used still match, including any set of callers it relied on. Reconstruct dependencies from trusted inputs. Treat an agent's proposed evidence as untrusted until checked.

Use the cheapest sufficient check.

1. Skip unaffected claims when the relevant inputs and dependencies are identical. An unchanged exported body alone is insufficient.
2. Generate only the [required comparisons](verification.md#checking-a-preservation-rule). A common contract determining one result per input settles actual equality once both implementations satisfy it. A common guarantee determining one observation settles observed equality. For a turn, the contract must also determine the request and the result for every legal reply.
3. For small finite domains, check all inputs. To compare guarantees, also consider unreturned values. Use exact set reasoning for supported predicates or enumerate the possible outputs. Report the bounds.
4. Otherwise accept a derivation the independent checker can validate, or report `unknown`. Samples and failed searches for a counterexample cannot establish a universal claim.

Carry the issued [resource budgets](resources.md#evidence-and-edits) across a proposal. A behavior-preserving edit can change work or peak storage. Recheck the affected bounds and keep unaffected proofs. A proposal cannot relax its own limits.

Keep proof, exhaustive finite checking, tests and measurements distinct. For an optimization, specify the workload, machine, baseline, metric and threshold independently. Time both versions under the same conditions. If the task requires an improvement, missing measurements leave it unresolved. A proposal can preserve behavior yet miss its performance target.

Measure from the original request to a correct decision. Include specification work, context size, generation cost, retries, tool calls and time waiting for people. Count every human interruption after the request, including clarifications, separately from automated reviews. Report unfinished tasks and incorrect acceptances alongside these experimental targets.

| Measure | Target |
|---|---|
| Additional human interactions for a routine edit or clear feature in Develop | 0 |
| Clarification rounds for an ambiguous request | Ideally 1 |
| Repeated approvals of an unchanged decision | 0 |
| [Completed warm checks](graph.md#how-to-judge-the-design) on representative private edits | ≤100 ms at p95 |

Run the [interaction cases](change-examples.md#interaction-cases) with fresh and warm caches. Repeat a fixed private edit while adding unrelated definitions. Measure lookup and validation separately to expose hidden whole-project work. Pending checks miss the latency target.

## Beyond a source change

A source decision says nothing by itself about emitted instructions or a running instance. Keep two later decisions separate.

**Release.** Bind the artifact to the accepted snapshot, compiler, target and build settings. Starting with the first native backend, compare the reference evaluator and executable on all permitted inputs of the small write example and the [execution cases](execution-examples.md#conformance-cases). Record disagreements and coverage. Translation validation can later justify stronger claims for supported instructions.

**Live handover.** Compare the actual running revision with the proposed release, even if intermediate source revisions were accepted. A migration must account for live state, exclusive resource ownership and unfinished work at a safe suspension point. Recheck live conditions before switching. A new rule for future requests grants no permission to reinterpret work already accepted. The [partial reply case](change-examples.md#an-accepted-change-can-still-be-unsafe-to-activate) is a design constraint for that future protocol.
