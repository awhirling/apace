# Apace 0 · Generics

For fixed arrays, [Compiler C](../compiler/c/readme.md#constants-and-array-lengths) supports templates with one unsigned length and explicit instances. It checks the lengths actually requested. The [local package implementation](../apps/package/readme.md#generic-definitions) supports functions and records parameterized by unsigned words.

Design draft extending the [type system](types.md) and [program graph](graph.md). The [worked cases](generic-examples.md) use the same table operation for bytes and names stored as byte strings.

**Give a generic definition one identity and one promise. Check that promise for every legal choice of types. Build the concrete versions a program uses.**

Consider a table that gives each new value the next available index. Looking up a value already present must work even when the table is full. That rule depends on equality, order of traversal and the table limit. It holds for bytes, names and entire records. The cost of comparing two records or keeping a name alive depends on the actual element type and data.

## Declaring and using parameters

Use one form for binding ordinary type parameters, one for reading them and one for supplying arguments. Braces below mean repetition.

```text
Parameters = (params Name { Name })
Parameter  = (param Name)
Reference  = Id | (of Id T { T })
```

`T` is an [ordinary type](types.md#which-types-exist), including a bound parameter or an applied type. Add an optional `params` as the first child of the part that declares the interface.

| Definition | Declared in | In scope throughout |
|---|---|---|
| `type` | `shape`, before the record or variant | The shape |
| `fn` | `contract`, before `in` | The contract and body, including `use` targets |
| `spec` | `signature`, before `in` | The signature and formula |

Omit the list for zero parameters. Require distinct names and resolve `(param t)` by binding position in its definition. Type parameters have their own namespace. An atom in a value expression never reads a type. The new form heads are contextual. Existing definitions keep their canonical bytes.

For example, these two bindings can coexist in one body. Each names a direct call to the [same lookup](generic-examples.md#lookup-and-insertion).

```lisp
(use find_byte (of @57ca77da77114b72aa3f44704c80f681 u8))
(use find_name (of @57ca77da77114b72aa3f44704c80f681 (slice u8)))
```

Write `(call find_name names wanted)`. Bind the type arguments once at `use`. The caller supplies ordinary arguments as usual. A generic caller can pass its own `(param t)` or a compound type such as `(pair (param t) u32)`.

| Position of a reference | Required target |
|---|---|
| Declared type, including the type in `make` and `tag` | `type` |
| `use` for a `call`, `forward` or `resume` | `fn` with the required calling and effect rules |
| `apply` in a specification expression | `spec` |
| Selected entry, service turn or commit | `fn` with all parameters resolved to concrete types |

Use a bare ID exactly for arity zero. Otherwise supply every argument explicitly in order. Reject a missing, extra or free argument even in an unused binding or unreachable arm. A generic definition cannot itself be passed as a type. An agent can ask for a suggested binding from local argument types. Only the recorded reference determines the target.

### Identity and substitution

An applied type is identified by its definition ID and ordered type arguments. Compare arguments recursively under the [usual type rules](types.md#giving-a-type-an-identity). Even an argument unused in the fields contributes to identity. Two applications with identical fields can deliberately distinguish indexes into different tables. Every application of the same ID and same arguments in a snapshot denotes the same type.

Resolve names to their own binders before substitution. Replace all parameter positions simultaneously. For example, a call passing the enclosing second parameter followed by its first reverses the order exactly once. A callee's spelling cannot capture a caller's parameter. Substitute throughout the signature, contracts, referenced types, formulas and body, including nested references. Value bindings and owner identities remain local to their original scopes.

When an algorithm takes both types and [behavior parameters](behavior.md#source-forms), supply `of` inside `with`. Substitute the types before checking the operations. Include the resolved bindings in each concrete reference.

Keep the existing parts as the units of an edit. Changing `params` requires scope on the declaring part. A coordinated spelling change can also require a body or formula edit. Keep spelling in canonical source. Compare resolved interfaces by position.

## Checking a definition

Give each parameter a fresh, fixed abstract type while checking its definition. Check every definition, including one with no users. Resolve a referenced signature with the supplied type arguments before applying [local inference](types.md#local-type-checking). Parameters cannot be solved by inferring a convenient concrete type from an operation or from the current callers.

| Available fact | Consequence |
|---|---|
| Every parameter stands for an ordinary value type | Copy and return its values, put them in ordinary aggregates and use `eq` on two values of that same type. |
| A parameter alone has no known shape | No field, tag, length, ordering, integer literal, arithmetic, default element or conversion follows from its name. |
| An enclosing constructor is known | Read the length of `(slice (param t))`, match `(option (param t))` or select a field of an applied record. |
| Two different parameters are independent | A body cannot compare their values for equality or substitute one for the other. A caller may supply the same type twice. |
| The representation is unknown | No source operation can inspect a type argument, choose a special implementation by type, or depend on its size. |

For example, `(as (option (param t)) none)` is valid. `(as (param t) 0)` is ill-typed even if every call so far supplies `u8`. A generic table can compare entire rows. To compare only a key, pass the keys explicitly or bind a [comparison operation](behavior.md#one-binding-with-two-uses) that knows the row shape.

### Ownership and effects

A type argument cannot be an owner, a loan, a linear pair, `(same dst)`, a capability, a slot or the specification type `integer`. Check this recursively. A formula can still have a separate `integer` argument. Array lengths and protocol limits keep their existing syntax. A vector's logical limit remains an ordinary runtime value.

An interface can place a parameter inside a known access mode. For a private helper taking `(vector (param t))`, require the usual [return of the same owner](dynamic-ownership.md#private-calls-and-guarantees) on every path. Reading a `(view (param t))` produces an ordinary element. Copying it can retain immutable backing. Freezing a local vector yields `(slice (param t))`. The checker knows every move and loan before it knows the storage layout.

A turn can declare `(post (param t))`. Check forwarding and the resume signature with the same substitution. An arbitrary element cannot be offered as a byte to `write`. At deployment the sender and receiver must agree on the complete concrete message type, including any unused type arguments. Pin the resolved resume reference and snapshot through settlement. Instantiation supplies no [authority](effects.md#three-separate-decisions).

## Checking a promise

The meaning of a generic definition is the family of ordinary definitions obtained by legal substitution. Every concrete ordinary type is inhabited. [Inductive data](recursion.md#finite-recursive-values) can make its domain infinite. There is no fixed finite list of type arguments. Treat the generic promise as covering future legal uses too.

1. Introduce arbitrary ordinary types for the parameters. In a proof, their elements support value equality with the usual equality laws. Every such type has at least one value. A proof can introduce an arbitrary element to show existence. This gives executable code no way to manufacture one.
2. Derive the [usual claims](verification.md#deriving-the-required-claims) under those bindings. For **each** type choice, prove the requirement defined on every input and the existence of at least one admitted input. Prove the guarantee defined for every typed result on every admitted input. Check the body, ownership and all legal interactions. A generic formula must be total at every choice.
3. To use checked evidence, replay its parameter list, bounds on scope and ordered substitution. Establish the call requirement using the actual values. Introduce the instantiated guarantee, keeping the implementation obligation. A formula application follows the same binding rule and [ordinary argument evaluation](specifications.md#reusable-definitions).
4. To discharge a universal claim, the arbitrary types must be fresh and no remaining assumption may restrict their choice. A derivation using the size of a byte, for example, can justify a particular build but cannot establish a generic equality law.

An equality test can branch on two equal or unequal elements. Do not assume a type has two distinct elements. A one-tag variant with no payload has just one value. A function requiring two different elements has an empty domain at that application even if every current use supplies bytes.

One legal concrete application can refute the general promise. Report the type arguments, typed values, source paths and failed claim. Replay a proposed counterexample against the original definition. Testing all applications in one build leaves the universal claim `unknown` without a coverage argument. A draft may still run an individual case.

### Small proofs by equality

For a fixed number of elements of one abstract type, split on **which values are equal**. Introduce each element in turn. It either equals the representative of one previous group or differs from every previous representative. These cases cover all possibilities. Use the existing proof rules for cases and substitution. Derive coverage from the elements and splits in the claim, even if an agent suggests the groups.

For a universal goal depending only on these equalities, check one symbolic case per partition. Keep all other obligations, including evaluation order and definedness. The [three-key example](generic-examples.md#five-ways-to-compare-three-keys) needs five cases. For a long sequence, use a loop invariant instead of enumerating all partitions.

A branch that introduces a distinct element assumes it exists on that path. It cannot establish that such an element exists at every type. In particular, choosing a fresh value in a proof of nonempty domain can fail at a singleton type. For a counterexample, supply a legal type and values realizing the pattern. For existential claims, check the actual witness under the original quantifiers.

## Changes and reuse

Protect a generic boundary for every legal substitution under its [issued rule](changes.md#choosing-a-rule). Match the parameter list by arity and position, all resolved type expressions, referenced shapes, owner mappings and slots. Follow references inside type arguments as well as fields. Changing a protected interface requires [interface evolution](changes.md#interface-evolution). A source edit targets an ID and part. There is no independently editable generated copy.

Compare both definitions with the same abstract types in corresponding positions. Check concrete uses separately. For example, adding a field to a record can change which rows a table lookup considers equal. The generic lookup proof may survive while a protected caller's record shape, equality and result change. A comparison cannot use two different shapes for one argument just because they share an ID.

Bind task expressions and observers to the protected parameters by position. Use one well-typed expression across all substitutions. An observer's result type must agree on both sides for each substitution. Treat a point in the comparison as a tuple of type arguments and input values. Check disjointness, outcomes and preservation over the entire family. A single concrete witness can establish that a case matters. For example, a case selecting unequal elements may select nothing at a one-value type. The function itself must still admit inputs at that type.

For a policy specific to one concrete operation, protect a concrete wrapper separately. Its callers and the shared definition retain their own protections. A grant to edit the wrapper cannot change the generic promise.

Return the failing generic definition and its local facts once in [agent focus](graph.md#what-an-agent-receives). Show the chain of references and actual arguments for a concrete failure. Group dependent failures under the common cause. A new application of a checked helper requires binding and caller checks. Reuse the general proof while its dependencies hold. A new caller still affects queries about callers. A changed shared formula can affect every application even when their bodies are unchanged.

## From source to concrete code

Check cycles on **definition IDs** before expanding applications. Follow type references in shape fields and all nested arguments, specification applications in formulas, and executable calls including forwarding and resume edges in their respective graphs. Within a [recursive group](recursion.md#finding-a-group), require unchanged type and behavior arguments in their original positions. Reject a call back at a larger type even when the ordinary input decreases. A finite use of a box containing another box is valid when the box definition itself has no cycle.

For the reference evaluator, bind a closed reference, meaning one with no free parameters. Carry its substitution through the selected snapshot. Type arguments perform no computation and take no positions among runtime operands. Keep reference evaluation order, faults and diagnostics. A source export can be generic. Each host entry selects a closed reference. Give separately callable external entries distinct bindings in the deployment.

For the first native implementation, specialize by concrete type arguments.

1. Start with the selected closed roots. Follow the reachable references under their enclosing substitutions. Include saved resumes, contracts needed at runtime, referenced shapes and nested formulas. Validate all source before dropping unused work.
2. Within a snapshot, identify each instance by definition ID and the canonical ordered list of closed arguments. Share identical requests, including those reached through different callers. Order by ID and then by canonical argument bytes. No generated ID enters the source graph.
3. Derive concrete layouts, equality and copy costs, retained backing, code size and [environment requirements](environments.md#accounting-for-memory). Keep these costs separate from the generic proof. Include the resolved arguments, relevant revisions, target and all facts used in the [object cache](compiler.md#fast-edits).
4. Compare specialized code with reference execution. Sharing one machine implementation across applications requires evidence that each calling convention, operation, diagnostic obligation and resource bound still holds. Equal layouts alone are insufficient.

After collapsing recursive groups, the acyclic graphs and unchanged arguments within each group bound expansion from a finite set of roots. Repeatedly pairing a parameter with itself can still produce very large types. Share repeated structures and account for expansion before materializing them. On tool exhaustion report unfinished work. On a target limit report the root and expansion path. Neither permits a weaker source decision.

Keep [revision B](../compiler/readme.md) unchanged. Start with parameterized records and variants, then formulas and pure functions, then owned arguments and turns. Compare the reader, checker, evaluator and native backend on the [worked cases](generic-examples.md) before using the feature in maintained compiler source. The [behavior extension](behavior.md) adds statically bound operations and laws. The [recursion extension](recursion.md) adds inductive values and checked descent. Compile-time value parameters and runtime function values remain separate design decisions.
