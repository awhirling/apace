# Apace 0 · Recursion and termination

Design draft extending [execution](execution.md), [types](types.md) and [verification](verification.md). The [worked cases](recursion-examples.md) search a sorted slice, walk a tree and check two mutually recursive functions.

**Every accepted pure call must finish on every admitted input. Before relying on a recursive call’s guarantee, prove that the problem got smaller.**

A binary search discards part of a slice. A tree traversal enters a child. Both can terminate on every input and still exceed a particular machine's stack or a service's work budget. Establish termination in the language and check those costs for the [execution environment](environments.md).

## Marking a recursive call

Keep the existing definition IDs, parts and signatures. Add two contextual expression heads.

| Expression | Where it can occur | Target |
|---|---|---|
| `(recur f args...)` | Body of a pure function | A direct `use` binding to a pure function in the same recursive group |
| `(reapply FormulaRef args...)` | Formula of a named specification | A direct reference to a specification in the same recursive group |

`recur` has the argument, ownership, evaluation and result rules of `call`. It returns a value to the calling expression. A body can make multiple recursive calls, including inside a loop or in either arm of `par`. It promises neither tail position nor frame reuse. `reapply` follows the rules of `apply`, including evaluation of unused arguments. It can never invoke executable code.

The reference evaluator runs a normal call under the same snapshot and static bindings. Check the callee's requirement, run its body and check its guarantee before continuing the caller. Preserve the first fault and its chain of invocations. The evaluator adds no implicit counter to the source. Bound the time and space of a draft run independently. Reaching a tool limit supplies no program result.

### Finding a group

Build the executable and specification graphs separately. Include syntactically present calls even under false guards, [possible behavior targets](behavior.md#graph-execution-and-builds), forwards and resumes. Check kinds, scopes and types before using any termination argument.

Find the strongly connected components on definition IDs. A component with several members or a self-edge is a recursive group. Collapse each group to a single vertex for dependency ordering. The checker derives membership from source. An agent cannot omit a difficult edge by proposing a smaller group.

1. Every edge inside an executable group must be a direct `recur`. Every edge inside a specification group must be a direct `reapply`. Keep `call` and `apply` between components. Reject a misplaced marker or an unmarked internal edge, even if unreachable.
2. No group can include a turn, forwarding edge, resume edge or invocation through an abstract operation. A recursive algorithm can call a bound predicate outside its group. A new binding that lets the predicate call back into the group fails the graph check. Sending a message is still a separate scheduling event.
3. Within a group keep the same ordered type parameters. Pass each parameter through at the same position. Keep the same operation signatures and pass each enclosing behavior or model unchanged by position. Establish the callee's laws. Parameter names and ordinary input and result types can differ. Reject growing, permuted or rebound static arguments on internal edges.
4. Recheck this structure for the whole snapshot and any additional roots before specializing. Register a group's signatures and concrete instances together before lowering bodies. Back references reuse those entries. A decreasing runtime value cannot justify an infinite sequence of types.

An ordinary edit that accidentally introduces a cycle still fails locally. To introduce mutual recursion deliberately, submit all required body edits together under the [existing scope rules](changes.md#scope-and-intent).

## Finite recursive values

Add one explicit form to a declared type's `shape`. This example uses the existing [generic parameter](generics.md#declaring-and-using-parameters) syntax.

```lisp
(shape
  (params t)
  (inductive
    (variant
      (leaf (param t))
      (fork (pair (self) (self))))))
```

`(self)` denotes the enclosing nominal type at exactly its current type arguments. A fork carries two values of that type. Use ordinary `tag` and exhaustive `match`. There is no new pointer type, null value or observable address.

- Allow `inductive` only around a variant. Require a recursive occurrence and at least one arm with no `self`, providing a finite base for every choice of parameters. All other payload types must be ordinary.
- Allow `self` as an immediate payload or under built-in pairs, options, arrays and slices in that shape. Do not pass it as an argument of another named type. It cannot appear outside the binder. Keep the graph of explicit type IDs acyclic. In particular a field naming its own ID remains invalid. Mutual recursion between data declarations is outside this first version.
- Form values by finitely many constructor applications to already formed values. A child can be shared. A value cannot contain itself. Compare tags and active payloads recursively by value. Repeated references to one child and separate equal children have the same meaning.
- Accept an inductive value as an ordinary argument, element, message or frozen result. Its descendants are immutable. A native representation can store children indirectly and reclaim them under the [same lifetime rules](dynamic-ownership.md#reclamation-and-sharing) as other immutable data.

**Every value is finite. Some types now have infinitely many values.** In particular, there is no largest finite binary tree. This also affects a pair, slice or generic application containing trees. Keep nonemptiness. Use finite enumeration only after establishing coverage of the actual domain. A deployment's depth limit alone cannot qualify a general source proof.

### Height and induction

In a specification, `(height tree)` is an exact `integer` for a value of a known inductive type. Its value is one plus the maximum height among the children at the active `self` positions. The maximum of an empty collection is zero. Follow only present payloads and actual sequence elements. A tree stored as the element of a leaf through `(param t)` is ordinary data at this level. Neither sharing nor physical layout changes height.

A checker can derive `height(child) < height(parent)` from a match and the projections leading to a child. Retain that path through local aliases. A newly constructed value needs its own argument for descent. Merely reading from the parent, copying it or visiting a different allocation supplies none.

To establish a property of all such values, check every constructor with arbitrary well-typed fields. Assume the property for its actual recursive children only. For a slice of children justify coverage of every position. Prove the property for the constructed value and discharge the hypotheses. The finite construction rule justifies this induction independently of any function traversing the data.

## Proving termination

Use a **rank** for each member, computed from the logical inputs at entry. All ranks in a group are nonempty tuples of the same length. Each coordinate is a nonnegative mathematical integer. Compare lexicographically. Earlier coordinates must agree up to the first strict decrease. Later coordinates may increase.

The checker tries direct children, shorter slices, smaller unsigned arguments, differences between established bounds and finally a phase number for mutual calls. It can also try combinations. A successful search leaves ordinary replayable evidence. An agent may supply a candidate in [proof focus](specifications.md#when-a-proof-gets-stuck).

```lisp
(hint 0 (for search_group)
  (decreases
    (search (len xs))))
```

Here `search` is a focus handle for a member. Give one row per member, followed by its coordinate expressions in that member's entry scope. Use the existing pure specification operations, exact arithmetic and previously established total formulas. Lift fixed integers exactly **after** checking their own arithmetic. A rank cannot refer to `result`, a later local, a live address, an executable call or a formula whose totality depends on this proof.

The rank belongs to evidence. It adds no public promise, runtime operand or approval step. The checker may replace a failing suggestion without changing source.

### Checking a group together

Process dependency components in order. Establish specification totality before relying on a formula in an executable contract. Check the usual structural rules on every arm, including unreachable ones. Then build a single induction over the group.

1. **Entry.** For a function, establish the [ordinary contract obligations](verification.md#deriving-the-required-claims) independently, including definedness on hypothetical results. Check each rank defined and nonnegative on all admitted inputs. For a specification, use every typed input, including every mathematical integer at an `integer` parameter. Cover all required type and model choices.
2. **Hypothesis.** Pick an arbitrary member and entry with rank `r`. Assume termination and correctness for every member on legal entries strictly below `r`. For a formula the corresponding hypothesis gives a defined value satisfying its defining equation at smaller arguments.
3. **Call site.** Under the current path facts prove the argument evaluations safe in order. Establish the callee requirement, then compare its rank on the actual arguments with `r`. The caller's entry rank stays fixed across moves and local updates. Only after proving strict decrease may this call use the hypothesis. No conclusion of the pending call can prove its own decrease.
4. **Continuation.** Retain the result and applicable guarantee of each established call. Check all remaining work, loop invariants and the member's own result. For two children compare each with the parent. For a nested call, finish checking its inner argument call first. A path proved impossible owes no dynamic decrease.
5. **Close.** Discharge the scoped hypotheses together after every member succeeds. Store one finite derivation with references to the individual sites. A pair of unchecked proofs citing each other establishes nothing.

The natural numbers admit no infinite strict descent. In a fixed-length tuple the first coordinate can decrease only finitely often, then the same argument applies to the suffix. Each frame has finitely many operations, bounded iterations and finitely many child calls once its smaller calls finish. Together these facts give termination. The argument also establishes a unique result for each recursive formula, so its applications need only unfold at the inputs required by a proof or evaluation.

### Failure and repair

| Observation | Decision |
|---|---|
| Unmarked cycle, changed static arguments, escaped owner or malformed application | Reject structurally. Show the cycle and offending path. |
| A proposed rank is constant on an edge | Reject that argument for descent. Try another measure or show the path impossible. |
| A mandatory termination argument is still missing | Return `unknown` with entry facts, actual arguments and the remaining inequality. |
| A reachable fault or a replayed sequence of pure calls reenters the identical complete invocation before it can return | Refute the relevant obligation. Check the actual path, snapshot, bindings and all inputs. Repeated calls after a return are harmless. |
| The evaluator exhausts its budget on a draft | Report unfinished evaluation. This establishes neither a fault nor divergence. |

A decreasing trace on a few inputs cannot establish the universal claim. A computation can also diverge without repeating an input, particularly in an unbounded specification domain. A cycle detector alone cannot decide termination.

## Execution costs and changes

A single natural rank `r` bounds simultaneously active calls along one path in its group by `r + 1`. For [total work](resources.md#combining-costs), count calls across all evaluated siblings. For a pair `(n, p)` with a proved bound `0 ≤ p ≤ k` throughout execution, use `n × (k + 1) + p` as a single decreasing integer. Without a bound on resets, the entry tuple alone need not give a numeric depth limit. Check entry and exit code, contract and formula evaluation, equality, ownership cleanup, other callees and simultaneous workers as part of the [storage plan](environments.md#accounting-for-memory).

For deep calls the implementation can use a checked explicit stack. For a tail call it may reuse a frame only after accounting for pending guarantees, cleanup, loans, saved arguments and diagnostic requirements. A view passed to a child must remain backed for its whole use. Each recursive activation has fresh local owners. An owner lent or moved by its caller follows the usual [private call rules](memory.md#private-calls-and-contracts).

An entry adapter accepting a tree must establish finite well-typed input before relying on the induction rules. For a representation with references, check ranges, tags, types and absence of cycles. Distinguish an active ancestor from an already validated shared child. Budget validation, traversal, retained backing and eventual release. A graph with few stored nodes can represent exponentially many logical occurrences. Bound each cost in the units the implementation actually pays. The [search example](resource-examples.md#four-reads-or-forty-one) counts body and contract work separately.

A host may admit only a checked input window. A source function may expose a limit and a defined refusal. A compiler cannot invent a depth cutoff, silently truncate a result or turn a stack shortfall into `none`. Termination also supplies no deadline, scheduler fairness or guarantee that an external operation settles. Keep [service progress](concurrency.md#reproduction-and-change-checking) separate.

Cache group membership, binding paths, entry conditions, relevant contracts and formulas, ranks and proofs of the actual edges. A formula edit can invalidate a rank even if it changes no public result. Replacing a proof alone cannot change a contract. Recheck membership on the combined candidate. A body edit may split or merge groups and invalidate a previous induction. For instance, removing the only return edge of a mutual group requires replacing any remaining `recur` between its former members with `call`. Reuse callers relying only on unchanged promises once the group's implementation checks hold again. Compare protected results under the [issued rule](changes.md#what-preservation-means). Switching from a loop to recursion can preserve every answer and still require new stack evidence.

Keep [revision B](../compiler/readme.md) unchanged. Start with direct pure recursion on slices and numbers, then mutual groups, inductive values and recursive formulas. Compare clean and incremental checking, the evaluator and the native backend on the [worked cases](recursion-examples.md) before using the extension in maintained compiler source.
