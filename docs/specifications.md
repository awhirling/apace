# Apace 0 · Specification expressions and proofs

Design draft for [contracts](execution.md#contracts-and-change-cases), [changes](changes.md) and [verification](verification.md). The [worked cases](specification-examples.md) check two implementations of a bounded layout calculation.

**Write what a result means once. Let the checker derive the obligations at each use.** For example, the space needed for a list of sections is the mathematical sum of their lengths. One implementation can accumulate bytes and stop before overflow. Another can subtract each length from a budget. Both can use the same definition of space needed.

Keep three things separate. A specification computes a value. A contract uses such values to say what a program promises. A proof establishes a claim about that promise. Changing a proof can make checking faster without changing either the program or its promise.

## Reusable definitions

Give a specification function a stable [graph ID](graph.md#what-gets-an-identity) and three parts. Braces denote repetition. Brackets mark optional content. Use [generic parameters](generics.md#declaring-and-using-parameters) and the [behavior grammar](behavior.md#source-forms) for `Models` and `FormulaRef`.

```text
Spec      = (spec Id (label Name) Signature (formula Expr))
Signature = (signature [ Parameters ] [ Models ] (in { (Name S) }) (out S))
S         = OrdinaryType | integer
Apply     = (apply FormulaRef { Expr }) | (reapply FormulaRef { Expr })
```

`label` is descriptive. `signature` fixes parameter order and result type. `formula` contains one expression of that result type. Check parameter names, scope and types as for functions. The only free value names in a formula are its parameters. Pass any needed input, result or legal reply explicitly. There is no implicit `result`, request, entry state, implementation or access to the caller's locals.

An `apply` targets a `spec` or an enclosing model parameter. Resolve type arguments and model references before checking value arguments. Prove a generic formula total for every ordinary type substitution and every total interpretation of its model parameters. Resolve all references, including those in unused definitions and dead arms. Reject missing targets, wrong kinds, incorrect arguments and unmarked cycles. Check the entire specification graph in dependency order by group. A local `use` belongs to an executable body and cannot rebind a formula. Focus handles expand to IDs before saving. New form heads are contextual, so existing value names such as `fits` remain valid.

Use `reapply` only in a named formula, targeting a direct member of its [recursive group](recursion.md#marking-a-recursive-call). Prove strict descent at every evaluated internal application. Establish totality together for the full group before using its formulas elsewhere. Contracts and proof hints continue to use `apply`.

On evaluation, compute each argument once, left to right. Bind these values by position in a fresh scope. Evaluate the formula and return its value. Even an unused argument can fault. Expanding a definition for a proof must preserve those obligations and avoid capturing names. A checker can share a resolved definition across uses.

**Every formula must be defined for every tuple of its declared inputs.** A total predicate may return `false`. Proving it always returns a boolean establishes nothing about which boolean it returns. Express a partial query with an option, a guard or a predicate describing the valid cases. Calling an unsafe definition only from guarded sites cannot establish the definition's own totality.

## Expression rules

Use the ordinary pure value forms, local `let`, short-circuit logic, conditionals, matches and the [integer rules](types.md#integers-and-bits). Both arms must type-check. Only evaluated operations must be defined. Keep `call`, `recur`, `loop`, `fold`, `par`, ownership transfers, effect dispatch and applications to executable targets out of specifications. An executable body cannot use `apply` or `reapply`. A contract can therefore describe a function without running that function again.

The surrounding check supplies the available observations. A memory contract may read logical [entry and return sequences](memory.md#private-calls-and-contracts) with `len` and `load`. For a [vector](dynamic-ownership.md#private-calls-and-guarantees) it may also read `limit`. A [turn guarantee](effects.md#checking-without-live-access) can inspect a normalized request and a reply on a path where one exists. Pass ordinary observations into a formula. An owner, loan, slot or pending operation cannot be an argument. An application does not expand the caller's access.

### Mathematical integers

`integer` denotes an exact mathematical integer in a specification. It can be a local, a specification parameter or a specification result. It has no runtime width, representation in an ordinary aggregate, or place in an executable signature. A proof for a formula with an `integer` parameter must cover every mathematical integer at that position. Testing a chosen machine range is insufficient.

| Form | Meaning |
|---|---|
| `(integer n)` | A decimal literal token denotes its exact value with the [usual spelling](types.md#integers-and-bits) and no machine range limit. |
| `(integer e)` | For a nonliteral operand, evaluate a fixed integer at its own width and lift its value exactly. |
| `(height tree)` | The [height of a finite inductive value](recursion.md#height-and-induction), counting a leaf as one. |
| `(sum a b)`, `(difference a b)`, `(product a b)` | Mathematical addition, subtraction and multiplication. |
| `(quotient a b)`, `(remainder a b)` | Truncate the quotient toward zero. The remainder is `a − quotient × b`. Fault only on a zero divisor after both operands are defined. |
| `(fits W x)` | Return whether the value of `x` lies within the fixed integer type `W`. No conversion takes place. |

The binary mathematical operations accept any combination of fixed and exact integers and return `integer`. `fits` accepts either kind. Resolve operands independently. A comparison with an exact integer uses mathematical values, including for `eq`. Otherwise retain the usual same-type rule. At an `integer` parameter or result use an exact expression, including an explicit lift for a fixed value. A bare numeral still follows [local inference](types.md#local-type-checking). No exact value can be converted back into a word, used as a range bound or used to index storage.

For example, `(fits u8 (sum 255 1))` is false. `(fits u8 (add 255 1))` faults before the test. `(quotient (i8 -128) -1)` is exactly 128. The corresponding `div` faults. Keep the range proof for any actual machine operation.

### Guards and finite collections

`(implies p q)` means `(if p q true)` for boolean operands. Establish that `p` is defined first. Only the true path can use `p` to justify evaluating `q`. This lets a guarantee describe an indexed result without reading outside the sequence on the other path.

| Form | Empty source | Nonempty source |
|---|---|---|
| `(all (x source) p)` | `true` | Every predicate result is true. |
| `(any (x source) p)` | `false` | At least one predicate result is true. |
| `(total (x source) e)` | Exact zero | Add the fixed or exact integer terms mathematically. |

Use an array, slice or `(range n)` where `n` has a fixed-width unsigned type. Evaluate the source once. Bind the item only inside the term, using [iteration order](execution.md#bounded-iteration). Evaluate the term at **every** position, stopping at the first fault. A true witness for `any` or a false witness for `all` cannot hide an undefined later term. After establishing definedness for the whole domain, one witness suffices for the corresponding truth or falsity claim.

For a proof, split a source at a valid cut into a prefix and suffix. Combine the two results with conjunction, disjunction or exact addition respectively. Both pieces must be defined. A range suffix retains its original item values. A slice's local indexes start at zero. Account for the offset when rewriting an indexed term. Never assume a sum grows with the prefix until every appended term is known to be nonnegative.

## Which version applies

Source and issued decisions have different lifetimes. Retain each reachable specification ID, ordered type arguments and model bindings, signature, formula, referenced type shape and applicable language or protocol version. Follow nested applications, even under guards. Labels can change independently.

| Use | Resolution |
|---|---|
| Function contract | Resolve in that function's snapshot. Compare head guarantees using head formulas with candidate guarantees using candidate formulas. |
| Issued case, standing observer, policy invariant or reserved contract | Bind the complete definitions when issued. Use that fixed meaning throughout the check, including on candidate values. |
| Evidence or hint | Bind references to the exact side of the claim and its checked context. An ID alone cannot identify a version in a comparison. |

An issued comparison must retain compatible input and result types. A missing pinned definition prevents replay. Never fall back to the candidate's definition. A changed starting contract, including a changed formula it uses, can invalidate an [exception on rebase](changes.md#concurrent-edits). A candidate edit alone cannot rewrite a frozen case.

Editing a formula requires scope on that part. A body grant gives none. Recheck all affected contracts and implementations, including uses outside the editable area. Apply each boundary's [preservation rule](changes.md#what-preservation-means) to what the two predicates mean. Equivalent rewrites can proceed in Develop under existing authority. Strict groups indirect edits to protected formulas with direct contract edits in the same review. An additional proof or a search retry changes no contract.

## What the checker does first

Derive the required claims independently of hints. Separate structural validity, definedness, truth of guarantees, preservation and any resource requirements. Reuse existing [checked evidence](verification.md#incremental-checking) by its actual dependencies. Try these inexpensive steps before asking an agent for help.

1. **Recover facts.** Introduce type bounds, lengths, active tags, guards on the current path and established requirements. Keep entry contents distinct from updated contents. An `ensure` totality check gets an arbitrary typed result. It cannot borrow facts proved only about the implementation's answer.
2. **Reduce expressions.** Evaluate constants, project known constructors, open the needed formula once with bound arguments and use checked callee guarantees at legal calls. Keep argument definedness even when the formula ignores a parameter. Never use the conclusion under proof as an input.
3. **Discharge local checks.** Generate bounds for each access, slice, shift, conversion and arithmetic operation. Try interval bounds and the [linear rule](verification.md#initial-proof-rules). In a guarded byte addition, for example, normalize `count ≤ size − sent` and combine it with `size ≤ 255`. Treat a product of two variables as a separate term until its needed properties have a proof.
4. **Try loop invariants.** For counts, sums and boolean folds, replace the whole source in the goal with the prefix already consumed. Try that relation between the prefix and the carried state. Check initialization, every update, early exit and exhaustion. A pattern match supplies a candidate invariant only.
5. **Try small partitions and witnesses.** Split by tags and boundary values. Replay proposed failures against the original claim. Track what remains uncovered. Stop within the task's budget and return `unknown` for unresolved claims.

All successful steps need a replayable derivation. For a formula application, replay argument checks, typed binding and substitution against the selected definition. For a finite collection, replay the empty case, a checked split or an item step and its coverage. For a range bound or `fits`, reconstruct the inequalities from the actual width and signedness. Reduce a prefix fact to a whole-source fact only on an exit that establishes that relation.

## When a proof gets stuck

Return one focused response per independent obstacle. Include the claim handle, snapshot and part, expression path, in-scope bindings, available facts, exact goal, reason search stopped and dependent goals it blocks. Include a replayable counterexample when one exists. Identify hypothetical results as such. An agent can expand any abbreviated definition or ask for the failed step. The [example exchange](specification-examples.md#repairing-a-proof) uses one loop invariant.

An agent can respond with an advisory hint, an [explicit proof](verification.md#what-an-agent-exchanges) or a source change within scope. Use `(hint 0 (for claim) suggestion)` for one suggestion. Names in a hint have only the meanings supplied in that claim's focus.

| Suggestion | Work the checker must do |
|---|---|
| `(fact p)` | Prove the boolean expression defined and true from facts already available at this point. Only then add it to this context. |
| `(split p)` | Establish definedness and prove the goal on both paths, or prove a path unreachable. |
| `(witness e)` | Check a typed, defined witness for an existential goal using only earlier bindings. Verify the instantiated predicate with all remaining quantifiers. |
| `(decreases (member e ...) ...)` | Check the [rank of every member](recursion.md#proving-termination) and prove a strict lexicographic decrease at every reachable internal call. |
| `(invariant p)` | Check a boolean at the named loop header. Prove entry and preservation and use it to check every exit. |

The loop focus supplies the incoming state, fixed inputs, frozen source, and a cursor counting items already consumed. Its type is `u32` for an array or slice and the bound's type for a range. The cursor equals the source length on exhaustion. The current item exists only on the step path. Check invariant definedness and truth at entry and on every successor under the induction hypothesis. The hypothesis applies only at the current header. A `stop` must establish its result immediately.

Hints add no source part, runtime check or trusted assumption. Reject stale bindings, circular dependencies and facts outside their scope. A failed suggestion can leave the original goal open. It refutes the program only if a separate replay establishes an actual violation. Save successful derivations and their dependencies so another agent can resume offline.

On a retry, return only changed facts, newly blocked work and remaining goals against the previous focus. If the base or binding has changed, refresh the affected context first. Group dependent failures behind the same missing fact. Retrying, splitting a claim or replacing a poor invariant requires no human decision. Escalate a change in the requested outcome under the existing [task rules](changes.md#scope-and-intent).

## Cost and bootstrap

Keep the [seed grammar](bootstrap-profile.md) unchanged. Add these forms to the general reader, evaluator and checker before using them in self-hosted source. Diagnostic execution evaluates contracts, including formula applications, under the same semantics as replay. Proof hints and task predicates never execute as part of a call.

For native contract checks, derive bounds at actual applications from operand ranges and finite source lengths. Account for intermediate signs, products, nested calls and the largest live partial sum. A final result of zero gives no bound on the preceding partial sums. Keep enough precision or report a target limitation. A checker exhausting time or space leaves the claim `unknown`. Removing an executable check still requires [applicable evidence](compiler.md#removing-runtime-checks).

Measure repeated private edits and a shared formula change separately. Record completed checks, search and replay time, invalidated claims, context bytes, agent retries and human interruptions. Count an unresolved check against the [warm latency target](graph.md#how-to-judge-the-design). Unrestricted recursion, arbitrary executable calls in contracts, infinite source iteration and unchecked assumptions remain outside this draft.
