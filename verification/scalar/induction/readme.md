# Proving a single source by induction

The authoring tool runs this Apace program when an ordinary single-source check returns `unknown`. Run [the example](../readme.md#check-larger-functions) through `apace-author`. The worker is private to the driver. It expects the canonical, compiler-checked source in the driver's working directory and a function ID.

## What counts as a proof

1. [Visit helpers](proof.draft) in dependency order, following IDs from the current source. Check each helper on its entire declared domain. A caller must also establish the callee's requirement at each call.
2. Evaluate the requirement on arbitrary typed inputs and check every operation for faults. Require a satisfying input using the full read semantics. An empty or undecided domain cannot pass.
3. Check the guarantee for faults on an independent prospective result. Evaluate the body, then check the guarantee on its actual answer. Capture each obligation with the assumptions available at that point. In particular, a later branch or a helper's guarantee cannot excuse an earlier fault.
4. Search for a violation of each obligation. Only an unsatisfiable query discharges it. A possible violation of an approximation, an unsupported operation, a resource limit or an incomplete response leaves the original verdict in place.

The [driver](../induction.draft) accepts a successful exit and an exact `proved` line from its [pinned worker](../pin.draft). It includes the worker digest in the report. Each request generates new obligations from the source. There is no directory of prior answers or external solver.

## Loops and calls

[Loops](loops.draft) use the actual initial state even for an empty range. For induction, the worker proves the initial invariant, takes an arbitrary iteration and incoming state satisfying it and checks every reached operation. Each `next` must reestablish the invariant at the successor index. Each `stop` contributes an answer. The worker also checks `finish` on an arbitrary state satisfying the invariant at the range bound. Small fixed loops can be expanded directly.

The [hint catalog](facts.draft) contains candidate invariants and helper guarantees for programs in this repository. Labels, loop variables and call sites select strategies. They do not establish facts. The worker proves a candidate on the current definition before using it in a caller. A stale hint can make a proof inconclusive. The [negative fixture](../tests/induction.apace) uses the name `separator` for a helper that violates the catalog's proposed bound.

- `inv` describes the state at a loop head. `@s` denotes the state and `@i` the iteration index. Dot paths select pair components and record fields. After an array index, list the components to read in order. For example, `(at @s base width)` reads the `width` field of the entry at `base` in the loop state. The checker uses this to prove the widths written by [claims](../checker.apace). Without a matching invariant the state is unrestricted.
- `cell` checks a property for an arbitrary array index `@j`. `instances` supplies additional indices at which the incoming property is needed. `bounded` checks both the prior array bound and each write.
- `post` adds a claim about a helper's actual answer. `inline`, `inline-in` and `unroll` choose where to expand code. The spelling-length hint uses the fact that equal arguments to one pure function have equal results.
- [Formulas](formula.draft) use unsigned 64-bit arithmetic for numeric terms. [Source operations](scalar.draft) retain their declared widths and checked semantics.

[Array reads](arrays.draft) follow writes and conditional updates. The first body check can leave reads at potentially equal indices independent. That admits extra behaviors, so an inconclusive check can retry with full index equality. For a nonzero symbolic divisor, a remainder can be any unsigned value below the divisor and at most the dividend. Division by zero is checked separately.

## Implementation and limits

[Bit vectors](bits.draft) and [arithmetic](arithmetic.draft) build a shared [Boolean circuit](aig.draft). The [SAT solver](sat.draft) uses watched literals, conflict analysis, learned clauses and restarts. It checks satisfying assignments against the circuit. The solver and symbolic evaluator are part of the verifier's trusted implementation.

The current worker accepts up to 1 MiB of canonical source and 1,024 active functions. It has finite expression, circuit and solver budgets. Some programs still require stronger invariants. The retry covers one source only and does not establish equivalence between revisions.

Run `.build/test .build/c2 verification` to exercise the [truth tables](../tests/solver.draft), [structured examples](../tests/product.draft), [scalar checks](../tests/run.draft) and [batch reports](../tests/batch.draft).
