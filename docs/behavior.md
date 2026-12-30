# Apace 0 · Abstraction over behavior

Design draft extending [generics](generics.md). The [worked cases](behavior-examples.md) filter entries and choose a winner. Both can use the same comparison, with different proof obligations.

**Let an algorithm ask for an operation. Let its caller bind the implementation and the formula that describes it. Check their agreement before use.**

A service can select every score at or above a threshold. The comparison is fixed when the service binds the filter. The threshold is ordinary data and can change with every request. The filter can also select names by length without inspecting a byte or knowing what a name is.

## One binding with two uses

Here `select`, `at_least` and `meets` are [focus handles](graph.md#what-an-agent-receives) for an algorithm, a pure function and a specification. Expand them to IDs when saving.

```lisp
(body
  (use eligible (with (of select u8 u8) (by at_least meets)))
  (call eligible scores minimum))
```

`of` supplies the element and context types. `with` supplies the behavior. The algorithm calls `at_least`. Its contract can reason about exactly the same comparison through `meets`. Neither the algorithm nor its caller performs a runtime search for an implementation.

| Inside the algorithm | Meaning |
|---|---|
| `(behaviors (keep (in (param t) (param c)) (out bool)))` | Require one pure, total operation on an element and a context. |
| `(call keep x context)` | Run the bound function on these two values. |
| `(apply (model keep) x context)` | Use its mathematical meaning in a specification expression. |
| `(pass keep)` | Forward the same implementation and model together to another algorithm. |

An operation is a **static parameter**. A binding is part of a reference in the program graph. It has no value representation, storage address or identity that a program can inspect. There is no hidden receiver. A selection that depends on runtime data can branch between two statically bound calls. Record both edges.

## Source forms

Use the [ordinary type parameters and references](generics.md#declaring-and-using-parameters). In this grammar `Ref` is a bare ID or an `of` reference, `T` an ordinary type, braces repetition and brackets optional content.

```text
Operation   = (Name (in { T }) (out T))
Behaviors   = (behaviors Operation { Operation })
Models      = (models Operation { Operation })
Laws        = (laws Law { Law })
Law         = (Name (in { (Name T) }) Expr)

FunctionRef = Ref | (with Ref Binding { Binding })
Binding     = (by Ref Ref) | (pass Name)
FormulaRef  = ModelRef | (with Ref ModelRef { ModelRef })
ModelRef    = Ref | (model Name)
```

- In a pure `fn` contract, allow `[ Behaviors [ Laws ] ]` after any `params` and before `in`. The operation names bind in that contract and body. They share the local namespace with call names. Reject duplicates and shadowing. Law names are unique within the list and identify obligations for diagnostics.
- In a `spec` signature, allow `[ Models ]` in the same position. The formula receives only the model functions. It must be total for **every** interpretation of them. Pass a model to another specification with `(apply (with Ref (model keep)) xs context)`. The surrounding formula's own result may still be a [mathematical integer](specifications.md#mathematical-integers).
- Use `FunctionRef` in `use` and at executable roots. Use `FormulaRef` after `apply`. Type declarations still take type arguments only. Omit `with` for a target with zero operations. Otherwise supply exactly one argument per operation in declaration order.
- In `by`, the first reference names a pure `fn` and the second a `spec`. Supply any type arguments explicitly. Each target must have no remaining behavior or model parameters. Use a named wrapper for a composed implementation and a named formula for its meaning. A `pass` names an enclosing behavior. A `model` names an enclosing behavior or model. No partial binding or replacement of half a forwarded pair.
- Substitute types first, then bind operations by position. For every model argument, require a total specification or enclosing model with the exact ordered input and output types. Resolve each name in its original scope. Distinct parameters may use the same provider. Validate unused bindings and both arms of every branch. The new forms are contextual. Existing source needs no extra fields.

This gives an agent one place to change an algorithm's policy. Inside the algorithm, `call` and `apply` continue to select different kinds of computation. A specification cannot call the implementation. A body cannot execute the model as a shortcut.

## What a provider promises

For `(by F M)`, match all ordered input types and the result type exactly after substitution. Require ordinary values throughout. Check the following for **every** argument tuple `x`, even if one particular algorithm uses only a small subset.

1. `M(x)` is defined. Use the normal specification totality check.
2. `F` admits `x`. Its guarantee permits exactly the singleton result `M(x)`.
3. `F` has a checked implementation meeting that contract, including every dependency.

A common certificate for step 2 is `(require true)` with `(ensure (eq result (apply M ...)))`. Accept equivalent contracts by evidence. A body that happens to match a formula while its contract permits a different answer fails this binding. An implementation change allowed by that weaker contract could otherwise invalidate the algorithm's proof.

Represent an expected failure in the result, for example `(option u32)` for a conversion. Wrap a partial operation in a total guard if necessary. A precondition inferred from today's callers cannot restrict future uses. If a behavior cannot yet be described by a total specification, keep it as a direct helper with its own contract.

### Runtime data and authority

A provider can use local vectors and loans like any pure function. Its parameters and result cannot carry live owners, views, slots or other behaviors. The enclosing algorithm can read an ordinary element from a private owner, call the operation on that value and then move the owner. Preserve the element's backing through every observation.

Pass configuration, keys and evolving state as explicit inputs. An operation that updates a state returns the next ordinary state. Use a bounded fold for sequential updates. The same model applied to equal inputs always gives equal outputs, including when the implementation is called in two parallel arms.

A turn can call a bound algorithm during preparation or use one as a pure resume function with the required signature. Pin the entire reference and snapshot through [settlement](effects.md#dispatch-and-settlement). A behavior cannot issue or forward an effect, select a capability or travel in a message. Keep external actions in the turn and its declared slots.

## Laws and evidence

A filter needs a boolean. A comparison used to select the best element needs more. A signature alone cannot rule out a comparison that prefers A to B, B to C and C to A.

Each law is a boolean [specification expression](specifications.md#expression-rules) universally quantified over its own listed inputs. It may use the enclosing type parameters, models and named specifications. It cannot read the algorithm's runtime inputs, body, `result` or local `use` bindings. Laws can relate multiple operations. Keep them on the algorithm requiring the property. The same operation can be suitable for one algorithm and unsuitable for another.

| Check | Evidence required |
|---|---|
| Define the laws | Prove each expression defined for all typed law inputs and all total models of the right signatures, before assuming any law. |
| Rule out contradictory demands | For each choice of ordinary types, establish that at least one tuple of total models satisfies all the laws together. A mathematical witness suffices at this step. |
| Check the algorithm | For every lawful tuple, prove its contract and implementation, including a nonempty input domain for that tuple. Each abstract call returns its model applied to the evaluated arguments. Preserve equality across repeated calls. |
| Bind a provider | Establish implementation agreement and prove every required law for the actual tuple. Bindings without laws still require agreement. A forwarding caller may use its own established assumptions to imply the callee's laws. |
| Use the algorithm | Substitute the models into the algorithm contract. Prove the ordinary call requirement. Retain the algorithm, binding and implementation obligations as dependencies. |

With no laws, ordinary result types are inhabited, so constant mathematical functions witness consistency. For a total preorder, the comparison returning true for every pair witnesses consistency even for a one-value type. This witness grants no permission to use a different comparison unchecked.

A proof can use only the assumptions available at its boundary. For example, a proposed binding cannot assume the transitivity it must establish. A named formula receiving a relation must guard every access even if one algorithm uses that formula only with lawful relations. A provider's proof cannot depend on the conclusion of the binding it is trying to justify.

Laws are proof obligations. They add no iteration over possible inputs at runtime. The checker can reuse one proof of transitivity across all algorithms that ask for that fact about the same model. It must still check every implementation bound to that model. In a draft, a concrete run executes the selected implementation and evaluates contract expressions with the selected model. Agreement on that run cannot discharge a binding.

Report a failed obligation at its source. Show the algorithm reference, operation position, chosen pair, law and counterexample when available. A transitivity failure has three input values and three comparison results. A failed search with no refutation leaves the obligation `unknown`. Present one failed binding with its dependent uses to the agent. Trying another implementation within scope needs no new human decision.

## Graph, execution and builds

Check the [graph rules](graph.md#what-lives-in-the-graph) after resolving behavior targets. Checking the algorithm and the provider separately can miss a call back into the algorithm.

1. Resolve all named references and their kinds. Record dependencies on both halves of each pair. In the executable graph include ordinary calls, `recur`, forwarding and resumes. In the formula graph include named applications and `reapply`. Track contract references to formulas separately.
2. For each operation position collect the possible target IDs from explicit bindings, including selected roots. Propagate these sets along `pass` and `model` references until no set grows. Track executable and formula targets separately. At each abstract call or model application add edges to its possible targets in the corresponding graph. Include dead arms. Keep each edge's origin for diagnostics.
3. Check cycles on definition IDs before expansion. Reject every cycle through an operation or model parameter. Only [explicit direct recursion](recursion.md#finding-a-group) with unchanged static arguments can qualify. Repeat the graph check when adding a binding or a root. An open parameter can remain abstract while checking its definition. A runnable root must resolve every position. The initial check conservatively combines bindings across uses. It may reject a cycle whose edges could only occur in different specializations. Report the contributing paths.
4. For evaluation carry the exact bindings of this invocation. Evaluate ordinary operands once in source order and invoke the selected definition in the same snapshot. In a diagnostic run check its contracts as usual. The target sets used for cycle checking never participate in dispatch.
5. Start with [specialization](generics.md#from-source-to-concrete-code). Include the algorithm ID, ordered type arguments and ordered resolved provider pairs in the instance key. A formula instance includes its ordered model references. Resolve forwarding before comparing keys. Use canonical reference bytes to break ties. Neither context values nor local aliases create specializations.

Generate direct calls. Inlining, sharing code or changing evaluation strategy still requires the usual evidence. Account for the number and cost of concrete calls, any runtime contract checks, retained data and peak storage. A comparator that scans a long byte string can dominate a short search. An algebraic law alone supplies no work bound.

## Changes and reuse

Protect the ordered operation signatures and their joint law predicate as part of the interface. Compare laws by meaning for every type choice and tuple of models. Strengthening excludes providers and weakening admits new ones. Either change requires [interface evolution](changes.md#interface-evolution). Renaming a binder consistently preserves its position. Canonical source still records the edit.

At an abstract boundary apply the [issued preservation rule](changes.md#what-preservation-means) with the **same lawful models** on both sides for every admissible choice. Bind task expressions and observers by position. At a concrete caller compare each side with its own actual bindings. Changing from smallest to largest can break a protected caller even though both comparisons are lawful and the shared algorithm is untouched. Keep issued cases and their model dependencies fixed at issuance.

Cache the proof of the algorithm, each provider agreement, law evidence, caller checks and specialized objects separately. Track the resolved formulas and revisions behind each claim. A new provider can reuse the algorithm proof. A changed body with the same model needs its own implementation and cost checks. A model edit can affect every bound contract, proof, observer and deployment that used it. Recheck cycles and [live replacement](concurrency.md#cancellation-and-upgrades) independently.

Keep the [revision B compiler](../compiler/readme.md) unchanged. Start with pure operations and explicit context, then forwarding and reusable model parameters, then laws and specialization. Check the [worked cases](behavior-examples.md) against the evaluator, checker and backend before using these forms in compiler source. Runtime closures, implicit instance selection, effectful parameters and operations accepting other operations as arguments remain outside this draft.
