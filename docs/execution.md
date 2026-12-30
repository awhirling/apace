# Apace 0 · Execution semantics

Design draft for the [program graph](graph.md). The [execution examples](execution-examples.md) give the reference evaluator and the first native backend the same cases to run.

**One invocation uses one snapshot.** Select the function ID, [concrete type arguments](generics.md#from-source-to-concrete-code) and [behavior bindings](behavior.md#graph-execution-and-builds). Bind the inputs to immutable values and evaluate the body to one result. Every call it makes uses that same snapshot. For an accepted pure function, the same admitted inputs always produce the same value. An [effectful turn](effects.md) also takes an explicit external answer when it issues a request.

Source order between definitions, graph traversal order, cache contents and the agent's working mode have no effect on that value. An editor can check a replacement while an invocation runs. It cannot redirect a call halfway through that invocation.

## What a call means

Before execution, the whole snapshot must have resolved references and consistent types. Reuse [unchanged checks](graph.md#what-to-cache) where possible. Check both arms of a branch, even when its condition is constant. Reject duplicate bindings, shadowing, missing targets, wrong argument counts, ill-typed expressions and cycles outside explicitly marked [recursive groups](recursion.md#finding-a-group). A call in an unselected arm still contributes an edge.

For a well-typed invocation, the reference evaluator follows these steps.

1. Bind arguments by position in a fresh local environment. For private [memory parameters](memory.md#private-calls-and-contracts), retain the logical entry contents for specifications. Evaluate `require` with those bindings.
2. If the requirement is false at the entry point, report `outside_domain` and leave the body unevaluated. At an internal call, a false requirement is a fault in the caller.
3. Evaluate the body under its input bindings. Its `use` entries resolve direct calls and perform no computation. The final expression supplies the result.
4. Evaluate `ensure` with the entry inputs and `result` bound to the returned value. A false guarantee is a fault in the callee. Otherwise return the value.

A fault stops evaluation at the first failing operation. Report the snapshot, function ID, type arguments, behavior bindings, part, expression path, call chain, relevant operands and loop index where applicable. Paths belong to this revision only. Keep enough input to reproduce the [failure](execution-examples.md#a-fault-an-agent-can-reproduce).

| Observation | Meaning |
|---|---|
| A value, including `none` | The invocation completed normally. |
| `outside_domain` | The entry point makes no promise on this input. There is no result to compare. |
| A fault | A required operation was undefined or a contract failed. A reachable fault rules out acceptance. |
| Evaluation stopped for lack of resources | The tool obtained no answer. An outstanding check remains `unknown`. |

The last row describes the tool. It cannot change a program's result. Faults cannot be caught or used for ordinary control flow. Represent expected failures as values.

## Values

The [type system](types.md) defines these ordinary values. They can be copied and returned across public boundaries. Inside a body, the [memory rules](memory.md) also permit exclusive buffers, [growable vectors](dynamic-ownership.md#operations) and scoped read-only views. They track access to initialized elements separately from the values stored there.

| Type | Values |
|---|---|
| `bool` | `false` and `true` |
| Fixed integers | Signed and unsigned words of 8, 16, 32 or 64 bits |
| `(option T)` | `none` or `(some v)` with `v` of type `T` |
| `(pair A B)` | Two ordered values, one of each type |
| `(array T N)` | Exactly `N` values of type `T`, indexed from zero |
| `(slice T)` | A sequence of `T` values with a `u32` length |
| Declared type with its arguments | A record with every field present or a variant with one active tag and its declared payload, if any |

Every value is finite, including each [inductive value](recursion.md#finite-recursive-values). An array length `N` in a type or `fill` is a decimal constant from zero through 4,294,967,295. A bare integer takes its [type from context](types.md#local-type-checking). An unconstrained nonnegative literal defaults to `u8`. Write `(u32 300)` to fix its type explicitly. Reject out-of-range literals during type checking. The [bootstrap grammar](bootstrap-profile.md#bytes-and-grammar) requires explicit wide literals.

Compare ordinary values of the same type by their contents, including tags, record fields, pair components and sequence elements. An absent payload has no readable bits. Storage addresses, padding, register widths and byte order are invisible here. A binding never changes its value. An implementation may share storage or reuse it after the last observation of the old value.

## Expressions and order

Evaluate ordinary operands once, from left to right. Finish each operand before starting the next. A name reads its bound value. Repeating an expression evaluates it again in the reference semantics. Bind an intermediate with `let` to use it more than once. The [parallel expression](concurrency.md#parallel-expressions) permits independent work to overlap while preserving this diagnostic order.

| Form | Evaluation |
|---|---|
| `(let x e body)` | Evaluate `e`, then evaluate `body` with `x` bound to that value. The binding exists only in `body`. |
| `(call f a b)` | Evaluate the arguments, then invoke the implementation bound to `f` by `use` or a behavior parameter. Use the arity and types of that target. |
| `(recur f a b)` | Call a direct member of the current recursive group with the same evaluation and return rules. Check [strict descent](recursion.md#proving-termination) separately. |
| `(if p yes no)` | Evaluate the boolean `p`, then exactly one arm. Both arms have the same type. |
| `(and p q)`, `(or p q)` | Evaluate `q` only when `p` is true for `and` or false for `or`. Both operands are booleans. |
| `(not p)` | Negate a boolean. |
| `(some e)`, `none` | Construct an option. Infer the type of `none` from context. Reject an unresolved type. |
| `(match e (none a) ((some x) b))` | Evaluate `e` once. Select `a` for absence or bind the payload to `x` in `b`. Require both arms and a common result type. |
| `make`, `field`, `tag`, variant `match` | Use the [declared shape](types.md#building-and-taking-apart-values). Only the selected match arm runs. |
| `(pair a b)`, `(first p)`, `(second p)` | Construct a pair or select a component of an evaluated pair. |
| `(par a b)` | Evaluate two independent pure expressions and join their results in source order. |
| `(fill T N v)` | Evaluate `v` of type `T` once, even for zero length. Produce an array of `N` copies. |
| `(slice a start count)` | Select a [bounded subsequence](types.md#slices-and-typed-storage) from an array or slice. |
| `(at a i)`, `(put a i v)` | Read one array or slice element, or produce a new array with that element replaced. The replacement has the element type. The original array is unchanged. |

For `at` and `put` the index is unsigned. After evaluating the operands, require `i < len(a)`. An invalid index faults. A guarded read in an unselected arm never takes place.

Use the [integer rules](types.md#integers-and-bits) for arithmetic, conversions and bit operations. Checked arithmetic faults on an unrepresentable result. There is no implicit widening, wrapping or saturation. `eq` compares two values of one type. `le`, `ge`, `gt` and `between` compare like integer types. `(between x lo hi)` means `lo ≤ x ≤ hi`. All comparisons return `bool`.

## Bounded iteration

Use one loop with an explicit state, a finite source and two ways to leave. In this schematic form `initial` and `updated` have type `S`. Both `answer` and `exhausted` have the loop's result type `R`.

```lisp
(loop (state initial) (item source)
  (if ready
    (stop answer)
    (next updated))
  (finish exhausted))
```

1. Evaluate `initial` once, then `source` once, in the surrounding environment. The source is an array or slice in ascending index order, or `(range n)` for an unsigned bound. A range supplies values of the bound's type from zero up to but excluding `n`. It needs no array allocation.
2. For each item, bind `state` to the current state and `item` to that item. Evaluate the step. `next` evaluates one new state and advances. All components of that state see the same old bindings.
3. `stop` evaluates the answer and immediately returns it from this loop. Skip all later items and `finish`.
4. On exhaustion, evaluate `finish` once with the current state in scope and the item out of scope. An empty source finishes with the initial state.

Every step path ends in one `next` or `stop`. A step can use `let`, `if`, `match` and [`unpack`](memory.md#checking-a-body) to reach that decision. These transfers belong to the innermost loop. They cannot escape through a call or appear in an ordinary value. A nested loop is itself a value expression.

The existing `fold` is shorthand. These forms have identical behavior.

```lisp
(fold (s init) (x items) update)

(loop (s init) (x items)
  (next update)
  (finish s))
```

The loop cursor belongs to the evaluator. A byte range ending at 255 visits 0 through 254. An array of 256 bytes visits all 256 positions because its cursor is independent of the element type. Bounded iteration ensures a finite number of steps. Calls within a recursive group additionally require a proof of descent. Nested loops can still be expensive.

## Contracts and change cases

Use the same value operations, bindings and branch rules in [specification expressions](specifications.md). An `apply` evaluates a total formula or model on explicit arguments. A named formula uses `reapply` inside its recursive group. Keep executable `call` and `recur`, loops, folds and `par` out of specifications. Two additional families of operations describe results independently of an implementation.

- `sum`, `difference`, `product`, `quotient` and `remainder` take two fixed or exact integer operands and produce an [exact integer](types.md#specifications-and-evidence). A comparison involving one uses mathematical values. Use `fits` to check representability. An exact integer may be bound locally or passed between specifications. It cannot become a runtime value or silently narrow to a byte.
- `(all (x source) predicate)` evaluates the source once and checks a boolean predicate for every item in iteration order. It is true when every item passes, including for an empty source. A false item cannot hide an undefined predicate later in the sequence. The same [collection rules](specifications.md#guards-and-finite-collections) apply to `any` and `total`. Use `implies` for a guarded predicate.

`require` and `ensure` must be boolean. Within a function only `ensure` can mention `result`. Task clauses use the [issued input bindings](changes.md#intentional-changes). `when` is boolean and `expect` has the output type. A boolean `expect_where` and a [preservation observer](changes.md#choosing-a-rule) can additionally refer to a hypothetical `result`. These expressions belong to the task or policy and add no executable code to the function.

Checking one invocation tests its actual result. [Acceptance](changes.md#what-preservation-means) also requires a defined precondition for every typed input and a defined postcondition for **every typed result** on admitted inputs. An implementation can return the right value and still have an invalid specification. A successful run cannot settle a universal claim by itself.

## From expressions to native code

Lower a body to locally numbered blocks with typed parameters. Each operation consumes earlier values in that block or values available on every path into it. Each block ends in a return, a jump with arguments or a conditional transfer. A join receives the selected arm's value. A loop header receives its cursor and state. Evaluate only the selected edge's arguments, then bind all destination parameters together.

Check edge argument types, value availability and the bounded origin of every back edge. Keep source locations as diagnostic metadata. The [block examples](execution-examples.md#lowering-a-guard) illustrate a possible internal representation. A compiler can lower directly to machine code without persisting blocks or interpreting graph IDs at runtime.

The reference evaluator defines results and diagnostic order. A native backend may inline calls, [remove proven checks](compiler.md#removing-runtime-checks) and reorder independent work if it preserves the defined result on every admitted input and introduces no observable fault. A machine instruction on a speculative path must be safe there. An external entry must establish its input requirements before relying on them. A diagnostic evaluator must still reproduce the reference fault on a failing draft.

Test the native backend against the reference evaluator before trusting optimizations. A target that cannot represent a required object or provide enough storage must report that limitation. It cannot truncate an array or substitute `none`.

## Where execution stops for now

The first reader and emitter can pass byte arrays, valid lengths and offsets explicitly. A [bounded allocator](memory-examples.md#two-live-allocations) can divide scratch storage inside an invocation. The [bootstrap process](bootstrap.md#a-bounded-host-interface) gives the compiler a pure entry point and a fixed adapter for exchanging bytes with its host.

The pure core has no address identity, shared mutation, external effects, suspension or implicit switch to a new revision. In the [effects extension](effects.md#dispatch-and-settlement) a host can retain an ordinary value and the identity of a pure resume function while an operation is pending. An optimizer's local block number cannot serve as a durable resume point. [Live handover](changes.md#beyond-a-source-change) needs explicit state, ownership and pending obligations at a defined boundary.
