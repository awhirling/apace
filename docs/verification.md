# Apace 0 · Verification and evidence

Design draft for the [program graph](graph.md) and [change model](changes.md). The [worked cases](verification-examples.md) give an independent checker concrete claims, evidence and expected verdicts.

**The checker decides what needs proving. Anyone can propose a proof.** An agent should usually submit just its edit. When a check gets stuck, the agent can help with the specific missing fact without taking control of the specification.

For example, a writer may need to show that a byte addition fits. The facts already available at that branch can establish the bound with two inequalities. The caller, the rest of the writer and the native executable each have other obligations. Keep the result of each check as small and reusable as its claim.

## What a verdict means

| Verdict on one claim | Required basis |
|---|---|
| `established` | Checked evidence covers the stated claim under the recorded assumptions. |
| `refuted` | A checked contradiction, static violation or replayable counterexample disproves that claim. |
| `unknown` | Neither conclusion has been established. Report the missing premise, unsupported rule, uncovered case or exhausted budget. |

An invalid proof attempt establishes nothing about the program. Discard the attempt, identify the failed step and try another method if useful. A counterexample must violate the **original claim**. A failed auxiliary lemma can simply mean the lemma was too strong.

After resolving scope and [conflicts](changes.md#concurrent-edits), the checker derives the required claims for the candidate. A refuted requirement rejects it. Otherwise any unresolved requirement gives `unknown`. Only when all requirements hold can [acceptance policy](changes.md#decisions-an-agent-can-act-on) consider review and publication. A proof cannot expand write scope, approve an exception or grant live authority. A person cannot turn a missing proof into a passing check by approving it.

## Who checks what

Separate proof search from replay. Agents, optimizers, test generators and solvers may suggest anything from a single input to a complete derivation. A small deterministic checker reconstructs the claim, checks each step and computes its own verdict. An external solver's answer alone has no force.

The trusted implementation includes the source and evidence readers, name and type resolution, claim generation, the reference semantics used in replay, the proof rules and the code that binds a decision to its inputs. Keep these parts inspectable and buildable in Apace. Checking a supplied derivation must work offline without the producer, an AI model or a live adapter. The [bootstrap checks](bootstrap.md#checking-the-tools-themselves) apply these rules to the toolchain itself.

The issuer supplies the task and policy. The language and protocol versions fix the semantics. A deployment can state environmental assumptions, such as eventual readiness. Record their source and the claims that depend on them. An agent cannot add a premise by writing it into a proof. Require evidence that the starting conditions can be met and that the environment admits executions under the stated assumptions. A delivery guarantee also needs a reachable case in which someone accepts work.

For offline checking, start with the expected task, snapshots and rule versions from the party requesting verification. Match the supplied material against those inputs. A complete proof for a weaker task would otherwise replay successfully. Review authority and any trusted source of observations must also come from outside the supplied proof.

Verification is relative to those inputs. It cannot establish that a natural-language request was understood correctly, that an adapter reports the truth or that the checker itself contains no bug.

## Deriving the required claims

Start from the complete candidate, the current accepted head and the issued task. Include the base where a change depends on starting conditions. For the first snapshot, omit the comparison with a predecessor. Regenerate the required set even when the proposal supplies no evidence or omits an affected definition. A maintained index can do this incrementally.

| Subject | Required questions |
|---|---|
| [Packages](packages.md#checking-a-locked-build) | Does the lock cover exactly the required releases and satisfy every incoming edge? Are contents, ownership, visibility and direct imports valid in the combined graph? |
| Snapshot | Do identities, bindings, types, call edges and exports form a valid graph? Are ownership and capability rules satisfied on every syntactic path? |
| [Specification](specifications.md#reusable-definitions) | Does every formula, even an unused one, terminate and return a defined value on every typed input? |
| Contract | Is `require` defined on every typed input? Is at least one input admitted? Is `ensure` defined for every typed result on every admitted input? |
| [Behavior](behavior.md#laws-and-evidence) | Are the laws defined and jointly satisfiable for every type choice? Does the algorithm work for every lawful tuple of models? Does each binding meet the laws and agree with its models? |
| [Recursive group](recursion.md#checking-a-group-together) | Are all internal edges eligible? Is the rank defined and nonnegative at entry? Does every evaluated internal call strictly decrease it after satisfying its requirements? |
| Implementation | On every admitted input, do executed operations stay defined, calls meet their requirements and all returns satisfy the guarantee? |
| Change | Do writes and interface changes have authority? Does every protected boundary satisfy its [preservation rule](changes.md#what-preservation-means) outside issued cases? Are the cases well-defined, disjoint, witnessed and met throughout their selections? |
| Turn | Is the request legal? Are silence, saved state, every legal reply and every resume covered? Is the guarantee defined over the [full protocol](effects.md#checking-without-live-access), including permitted requests the body never makes? |
| Service | Does the plan initialize correctly and preserve its invariants across every legal transition? Does it meet the required safety, progress and resource bounds? |
| [Resource budget](resources.md#a-checkable-budget) | Does the pinned model cover the requested quantity and scope? Does the bound hold for every legal input and execution, including unfinished prefixes? |
| [Foreign interface](foreign.md#evidence-and-evolution) | Do the adapters implement the selected schema, status and lifetime rules on valid and malformed input? What evidence or authorized assumptions cover provider behavior and confinement? |
| [Execution environment](environments.md#resolving-a-build) | For the selected roots and deployment, do the providers meet the required protocols? Do the chosen layouts, retained values and overlapping phases fit the declared reservations under the stated assumptions? |

Generate local claims from typed expressions and their evaluation paths. Check both arms for structural errors. For a fault such as overflow, use the conditions under which that operation actually executes. Establish that a guard is defined before using its truth or falsity. Apply the same rule to short-circuit expressions and optional payloads.

At a call, prove the callee's precondition on the actual arguments. Within a recursive group also prove descent from the current entry before appealing to the induction hypothesis. The caller may then reason about an arbitrary result satisfying the callee's guarantee. Record that reasoning as conditional on the callee contract. Separately require a valid implementation of every callee in the selected snapshot. An unchanged caller proof cannot cover a broken helper.

If this abstraction admits a troublesome result that the callee never produces, inspect the relevant implementation or seek a stronger lemma. A hypothetical result can refute a claim about **allowed** values. Refuting an actual execution requires a realizable path.

For example, [edit A](graph-examples.md#two-edits-against-the-same-snapshot) removes a guard from `plan_write`. The checker can establish preservation by combining four facts.

1. The original and candidate public contracts, including any referenced formulas, are identical and well-defined.
2. The public postcondition determines exactly one result per admitted input.
3. The accepted implementation already satisfies that contract.
4. The new call is legal on the entire public domain, the helper's guarantee implies the public result, and the helper satisfies its guarantee in the candidate.

The first fact establishes equal domains and allowed results. All four together establish equal actual results. No comparison of two machine executions is necessary. When a contract permits several values, the fourth fact alone leaves the choice open.

### Checking a preservation rule

For the [three pure policies](changes.md#what-preservation-means), derive the following obligations from the issued task and governing project policy. Let `P_S(x, y)` denote the postcondition of snapshot `S` evaluated with output `y`. Exclude only authorized selections and check each selection separately.

First establish that both sides use the same signature, including every [reachable type shape](types.md#changing-a-type). A new tag or a changed field can alter the domain of `y` while leaving the function's text intact. Check interface evolution before comparing results.

1. Prove that every old input is admitted. For `exact` and `observable` also prove the converse. For each common input and every typed result prove `P_C(x, y) ⇒ P_H(x, y)`. This establishes `contract` once both programs are valid. Comparing actual results is unnecessary for this policy.
2. For `exact` prove the reverse predicate implication and equality of actual answers.
3. For `observable` validate the fixed observer and compare the actual observations. The implication in step 1 already shows that every permitted candidate observation was permitted before. To prove the converse, for **every** old permitted `y` exhibit or establish the existence of a candidate-permitted `z` with the same observation on that input. A witness may depend on the input and `y`.

When the old guarantee permits only one observation for an input, validity and refinement already force the candidate to have it. When it permits several, compare the projected sets and actual observations separately. A single absent raw value cannot refute projected coverage. Rule out every permitted replacement with the same observation. An unsuccessful search leaves that claim `unknown`.

Check a combined observation with one replacement `z` for the entire tuple. Under fixed rules and bindings, each policy is transitive on inputs covered at every step. A chain of verified comparisons can establish preservation across revisions only where the same obligations apply throughout. Check exceptions, changed observers and skipped coverage separately. Live activation still needs its own evidence.

For a [behavioral diff](changes.md#verified-behavioral-diffs), check a proposed region against the actual difference predicate in both directions. Prove each reported before and after value. An `adopt` case additionally needs a complete replayable report with the correct reference and approved outcome. Derive requirements independently on all other inputs and boundaries. A candidate cannot choose its own exclusions by supplying a report.

For a new export, check the reserved identity, name, declared contract, initial policy and implementation. For a retirement, validate the authorized removal and outstanding compatibility requirements. Include negative facts such as the absence of an existing binding. Continue checking all surviving claims.

## Evidence and replay

A claim identifies a precise proposition. Its context contains the relevant definition IDs and parts, local path, typed variables, quantifiers, domain, available facts, rule versions and external assumptions. A comparison names both sides and the relation being checked. Include a task clause, protocol, deployment or target only where it matters.

A proof is a finite graph of steps. Each step names a rule and its inputs. References may use only earlier steps, checked prerequisites and facts in scope. The checker reconstructs each conclusion and compares it with the required goal. Discard proofs with missing premises, cycles, facts imported from another branch, unknown rules or extra assumptions. A case split must cover its parent domain. A premise introduced in one case expires at the end of that case.

Keep required claims distinct from auxiliary ones. Every required claim must hold. For each claim, one complete derivation suffices. A proof may introduce an auxiliary claim, such as a loop invariant, and must establish it before relying on it. Abandoning that proof also removes the need for its auxiliary claims unless another proof uses them.

For `∀ x. P(x)` a refutation supplies an in-domain `x` and establishes `¬P(x)`. For `∃ x. P(x)` a success supplies a witness or a checked existence proof. Failure to find one leaves existence unresolved. A claim with both kinds of quantifier keeps their order. In particular, for every admitted input the selected request must work for **all** its legal replies. The program cannot choose a different request after seeing a reply.

### Initial proof rules

| Rule | What the checker replays |
|---|---|
| Structural check | Reconstruct types, call targets, owner identities, loans, slot mappings and graph constraints from source. |
| Evaluation | Evaluate a closed expression or replay a witness using the specified snapshot and reference rules. |
| [Generic definition](generics.md#checking-a-promise) | Check the claim under fresh, arbitrary ordinary types. At a use, verify the ordered type substitution and its scope before using the instantiated claim. |
| [Behavior application](behavior.md#what-a-provider-promises) | Verify the ordered bindings, scope, exact agreement and required laws. Use the same model on repeated calls. Retain the implementation obligations. |
| Contract application | Bind the actual arguments, establish the requirement and introduce the return guarantee with the callee obligation recorded. |
| Formula application | Establish argument definedness in order. Bind the values and expand the checked formula from the correct snapshot, preserving local scope. |
| Finite collections | Check term definedness over the full source. Replay the [empty case, split or item step](specifications.md#guards-and-finite-collections) with matching bounds, item values and coverage. |
| Substitution | Replace equals of the same type in a defined, pure expression. Reduce a branch only with its condition established. |
| Cases | Generate every alternative of a boolean, tag or checked partition, including [equality patterns](generics.md#small-proofs-by-equality) for abstract elements. Establish the goal on every reachable alternative. Prove any claimed exclusion. |
| Linear arithmetic | Combine known integer inequalities with nonnegative integer weights. Check the normalized result using exact arithmetic. |
| Enumeration | Derive the finite domain from the claim and check each member. The checker can verify a partition and combine completed pieces. |
| Structural induction | Cover every constructor with arbitrary legal payloads. Use the property only on [recursive children](recursion.md#height-and-induction) and discharge each case. |
| Well-founded induction | Check all members together. Scope the hypothesis to legal entries with strictly smaller ranks. Discharge it after checking every member. |
| [Resource composition](resources.md#combining-costs) | Reconstruct charges, releases and surviving obligations. Check the cost of each transition, any amortized bound and every required peak separately. |
| Loop and state induction | Check initialization, preservation and every exit of a loop or state invariant. Scope the induction hypothesis to the step. |

For arithmetic, translate `a ≤ b` to `a − b ≤ 0` and `a < b` to `a − b + 1 ≤ 0` over mathematical integers. Collect coefficients by bound variable. A weighted sum proves the target when the variable coefficients match and the sum's constant is at least the target's constant. Only interpret a machine operation as its mathematical result once its range is justified. To prove the operation's own safety, work on the mathematical expression over its already defined operands.

For enumeration, establish coverage from actual members or checked, disjoint ranges. A count of successful checks cannot reveal a repeated input and a missing one. A proof covering a reduced domain needs an independent reason the omitted dimensions do not matter. For array or slice equality, prove equal lengths and equal elements at an arbitrary in-bounds index. For variants, establish equal tags and equality of any active payload.

For a loop, establish the invariant on entry. Consider an arbitrary header state satisfying the invariant and loop bounds. Reestablish the invariant on every `next`. Check every `stop` and `finish` against the exit requirement, including the empty case. The source supplies the finite bound. A service may run indefinitely. Its invariant must imply the required safety property. A progress claim additionally needs a well-founded decrease or another checked argument under explicit scheduling and environment assumptions.

### Limits of evidence

| Evidence | What it can establish |
|---|---|
| Checked derivation or complete finite replay | A universal claim within its stated domain |
| Valid input or trace | Existence, a concrete failure, or the result of that particular case |
| Tests, fuzzing or bounded schedule exploration | The specified test obligation and any reproduced failures |
| Measurements | The specified statistic under recorded experimental conditions |

A passing sample never establishes an unrestricted guarantee. A depth limit establishes at most a depth-bounded property unless a separate argument proves completeness. A timing sample cannot prove a worst-case execution bound. If the task asks for a measurement, bind the workload, target, build, baseline, method, repetitions and threshold before running it.

Accept observations only from a runner authorized by the task. Check that the run covers the required cases, includes failures and uses the specified artifacts and settings. Recompute the statistic and decision from the recorded observations. Missing required runs leave the claim unresolved. A complete run below a required minimum refutes that performance claim.

## What an agent exchanges

Use [focus handles](graph.md#what-an-agent-receives) for the current claim and its facts. Return the smallest useful goal, the surrounding path, relevant prerequisites, any witness and the reason a check stopped. Group blocked claims by their missing prerequisite. One successful proof can unblock every dependent check. The agent can supply a witness, a partition, a local proof, an invariant or a revised implementation. It can ask for wider context.

Try [automatic deductions](specifications.md#what-the-checker-does-first) first. A [proof hint](specifications.md#when-a-proof-gets-stuck) asks the checker to try a fact, split, witness or invariant. Keep only independently established steps. The [budget example](specification-examples.md#repairing-a-proof) shows why a failed invariant can leave the program claim open.

```lisp
(evidence 0
  (for add_safe)
  (by (linear (1 fits) (1 size_limit))))
```

This [two-premise proof](verification-examples.md#proving-a-byte-addition) is a proposed interchange form. `add_safe` denotes a checker-issued claim. `fits` and `size_limit` refer to facts in that claim. Changing the names in a submission cannot change the facts available to the checker.

In Vibe the agent can focus on a few claims and leave others open. Show that scope on every result. Promotion derives the full set again. In Develop, retry an unresolved check within the issued task and budget. Return a confirmed witness to the author immediately. Neither action requires a new human decision.

Evidence lives alongside the change decision. It adds no function part and has no runtime behavior. An export for offline replay includes the task and relevant policy, exact source and plan inputs or resolvable references, rule versions, expanded claim bindings, derivations and any required observations. Reconstruct the required claims independently, even if the bundle contains a list of them. A missing input leaves the affected claim unresolved. An observation can be audited as recorded without claiming the experiment was repeated.

Treat proof material as data. Bound decoding, integer sizes, work and memory. A limit hit stops that attempt without truncating arithmetic or skipping a premise. Never run submitted proof code with host capabilities. Use model inputs in replay. Keep [live capabilities and sensitive payloads](effects.md#checking-without-live-access) out of evidence bundles.

## Incremental checking

After checking a claim, retain its verdict, exact statement, method, coverage, assumptions, prerequisites and every source or configuration fact read. Derive dependencies while checking. Include negative facts such as an empty set of callers. Keep the complete snapshot identities on the decision while allowing a local result to survive unrelated edits.

Bind each comparison to its rule, observer contents and bindings, transitive formula dependencies on each side, case exclusions and relevant interface versions. Reuse common subclaims such as domain inclusion independently. A cached `contract` verdict cannot answer `exact`. An observation of success cannot answer a new observation of the returned position. Retain the proof of coverage for a complete diff separately from its example witnesses.

1. Resolve the candidate on the current head. Refresh changed parts, graph queries and required claims.
2. Reuse a previously checked result only if its statement, relevant rule versions, assumptions and read dependencies still match. Reestablish the required prerequisites in this candidate. A lookup key alone is insufficient.
3. Check the remaining claims in dependency order. Replay relevant past failures as cheap tests on the new candidate. Prefer direct typing and range facts, small local derivations and checked contracts before large searches. Independent claims can run in parallel.
4. Aggregate the required verdicts and recheck the head, task and permissions at publication. Preserve still-applicable [human decisions](changes.md#which-decisions-carry-forward) independently of proof reuse.

Only the checker can populate its trusted working cache. Treat imported or unauthenticated stored results as proof suggestions and replay them. If the cache is lost, the same evidence and sufficient budget must reproduce the verdict. A budget-limited `unknown` can retain completed subclaims for a retry. Never promote it to success or let it prevent a stronger attempt.

If checked evidence both establishes and refutes the same claim in the same context, stop publication. Report a checker inconsistency, isolate the affected cache entries and retain the two derivations for diagnosis. Arrival order must never decide the outcome.

Measure completed warm decisions against the [100 ms target](graph.md#how-to-judge-the-design). Record time spent finding evidence separately from replay, cache validation and invalidation. Include all of them in end-to-end time. Report which claims ran, which were reused and why. A pending check misses the target.

## Scope of a decision

**Source.** Establish the candidate's language-level obligations and authorized differences. A task may additionally require tests, measurements or deployment-specific claims.

**[Release](releases.md).** Bind evidence to the emitted artifact, compiler, target, settings and relevant runtime. Compare reference and native behavior on the required fixtures. Only checked translation evidence or exhaustive comparison over an explicitly covered domain supports a corresponding equivalence claim. The [APV draft](apv.md) shows how to carry and replay evidence separately from an APX image.

For [runtime check removal](compiler.md#from-a-source-fact-to-a-native-operation), reuse the established source claim and separately check its application at the transformed operation. A failed optimization attempt can leave a guarded build available. Once an artifact relies on a removal, the supporting evidence is required for that artifact. The [build report](compiler.md#what-the-build-reports) points to those obligations. Reconstruct them independently during replay.

**Activation.** Recheck live grants, generations, work, queue capacity, pending operations and migration conditions at the actual switch. A cached proof of the migration rule can explain why it is safe *if* its premises hold. It cannot establish that the old writer has just settled.
