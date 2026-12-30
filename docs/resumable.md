# Apace 0 · Resumable computations

Proposed extension to [execution](execution.md), [termination](recursion.md) and [resource accounting](resources.md). The [worked cases](resumable-examples.md) follow links until one points to itself, then search an unbounded sequence of candidates.

**Prove that the next step finishes. State separately when the whole computation must finish.** A solver can keep looking without pretending that a pause means “no solution.” It needs no inbox, worker of its own or permission to observe the environment.

| Form | What an accepted invocation promises |
|---|---|
| Ordinary pure function | On every admitted input it returns a value satisfying its guarantee. |
| Resumable computation | Initialization and each step terminate. Each step produces a valid successor or a final value satisfying the guarantee. |
| Effectful turn | Its preparation and completion computations terminate. An external operation may stay pending. |

One standalone computation can run without a service. A service can also use the bounded interface. A computation alone has no concept of waiting for input. A parser that needs more bytes must return that fact as a value and let a caller obtain the bytes.

## Source form

Keep the existing `fn` identity and parts. Add the marker `(resumable)` after `out` in the contract. It is part of the calling convention and excludes `effects`. Use ordinary inputs and an ordinary final result. Keep [type parameters](generics.md#declaring-and-using-parameters), [behavior parameters](behavior.md#source-forms), `require` and `ensure` in their usual positions. The guarantee describes a **finished** result. It says nothing about a paused search.

A resumable body ends in one `iterate` after any `use` bindings. Here is the whole algorithm for finding a fixed point in a table, assuming all indexes are valid.

```lisp
(body
  (iterate (pos start)
    (let successor (at links pos)
      (if (eq successor pos)
        (stop pos)
        (next successor)))))
```

Infer the ordinary state type `S` from the initializer independently of its uses, as for a [bounded loop](execution.md#bounded-iteration). The state name is local to the step. The original inputs stay available and immutable. The initializer and all step operands use the existing pure expression rules. A step may branch with `if` or `match` and use `let` or `unpack`. Every path ends in exactly one transfer.

- `(next e)` computes the next `S` using the old bindings. The compiler inserts a possible suspension **after** evaluating `e` and before entering another step.
- `(stop e)` computes the declared result and checks the guarantee using the original inputs. This step finishes the computation.

An inner finite loop owns its own transfers. A `next` cannot jump out of a helper or escape an inner loop. For multiple phases, carry a variant as `S` and match it at the top. Only the outer `iterate` can repeat without a bound. The compiler generates the state storage, step counter and return to the driver. An author writes no save or restore code.

### Keeping ordinary calls total

Use `use` with the same static references and [visibility rules](packages.md#which-references-need-an-import) as a direct call. A resumable target can be selected as a computation root or used by `within` below. Reject it as the target of `call`, `recur`, `forward`, an effect resume, a service turn or commit, a behavior implementation or a [synchronous foreign export](foreign.md#calling-a-pure-export). An ordinary wrapper can offer a bounded observation. Specifications cannot execute any of these forms.

Include every `within` edge in the executable graph, even with zero steps or in a dead arm. Reject cycles through these edges, including a return path through a bound behavior. The only permitted call cycles remain the existing [decreasing recursive groups](recursion.md#finding-a-group). The `next` transfer inside `iterate` is local control flow. It creates no call or new stack frame.

## What one step means

For a fixed snapshot and fully bound target, write `x` for the original arguments. The checker derives two pure computations from the body.

```text
initialize(x) → s
step(x, s)    → next(s') | stop(r)
```

The driver offers two execution operations. These are runner requests, outside the expression language. Bind a closed root at the first request and keep it fixed through every advance.

| Request | Decision |
|---|---|
| `start(f, x)` | Check the entry requirements. On success evaluate the initializer once and produce a ready checkpoint. No steps yet. |
| `advance(checkpoint, n)` | Run at most `n` steps. Return `paused(successor)` on exhaustion or `finished(result)` at the first successful stop. |

Use a `u32` allowance per request. Evaluate a complete step whenever the remaining allowance is positive. Charge one step for either transfer. A stop on the last available step wins. A next on the last available step pauses **without testing the new state**. With zero steps return paused at the same logical position. No lookahead, implicit extra iteration or reset of the original arguments is permitted.

A checkpoint denotes the selected computation, its arguments and its current state. The body cannot inspect how many steps remain, how often it paused, a clock, host capacity or cancellation. A new grant of steps changes only how far execution proceeds. There is no lifetime `u32` counter. In proofs, number completed steps with mathematical integers.

### Splitting the work

Advancing by `a` and, if still paused, by `b` has the same logical outcome as advancing by `a + b`. Compare with the mathematical sequence when the sum exceeds a single request's range. A stop in the first part ends both runs. Otherwise both continue at precisely the same state after `a` steps. Induction on the remaining steps gives the result for any finite partition, including zero-length pieces.

This law covers the result, logical state and first source fault under the same inputs and snapshot. It excludes cancellation, host failures and physical scheduling costs. Two dispatches can cost more than one. No theorem about partitioning implies that a stop will ever occur.

### A bounded expression

`(within f n args...)` is a total pure expression of type `(option R)`, where `R` is the final result type of the resumable binding `f`. Evaluate `n` as `u32` and the arguments once in order, then initialize and advance as above. Return `(some r)` on completion. On a pause discard the private state and return `none`. This is an explicit limit on the requested computation. A checker timeout or exhausted host reservation cannot produce that value.

Check argument validity and initialization even for zero. At an internal use, failing the callee's `require` is a caller fault. An entry outside its domain still reports `outside_domain`. Preserve the first diagnostic fault in initialization, a step or a guarantee. Never turn a fault into a pause.

A solver whose result is `(option answer)` has three distinguishable observations.

| Expression result | Meaning |
|---|---|
| `none` | No final answer within the requested steps. |
| `(some none)` | The solver finished and returned its negative answer. |
| `(some (some a))` | The solver finished with answer `a`. |

Repeating `within` starts over. Use the driver to keep work between requests. The caller of `within` never suspends. A resumable step may itself use `within` on a different, acyclic dependency. All of that bounded work belongs to the one outer step.

## What the checker proves

Start with the [usual contract and binding checks](verification.md#deriving-the-required-claims), including a nonempty admitted domain and a guarantee defined for **every** typed result on every admitted input. For a resumable definition replace the ordinary unconditional return obligation with induction over finite execution prefixes.

1. **Initialization.** For each admitted `x`, prove initialization terminates safely and establishes a state invariant `I(x, s)`.
2. **Step.** From the original requirement and `I(x, s)`, prove the step finishes safely. Check all evaluated accesses, arithmetic, finite loops, call requirements, termination of helpers and ownership paths.
3. **Continue.** At each `next` prove `I(x, s')`. No decrease is required across this edge.
4. **Finish.** At each `stop` prove `ensure(x, r)`. A paused checkpoint cannot supply a result or justify any fact from `ensure`.

Try `true`, type bounds, preserved guards and existing loop hints first. An agent can supply an inductive invariant as [proof evidence](specifications.md#when-a-proof-gets-stuck). It must be defined on the admitted inputs and all candidate states of the right type. It has no effect on the implementation or public contract. A failure on an unreachable state may refute the proposed invariant alone.

### Progress is a separate promise

An infinite sequence of safe steps is permitted. Even `(ensure false)` could hold vacuously if nothing ever stops. Report the completion guarantee separately from safety. A proof that every returned answer is correct cannot discharge a request to find an answer.

An issued task or policy may require either of these claims on a defined, feasible subset of admitted inputs. For a generic target, include the relevant lawful bindings.

```text
(progress target (when predicate) (eventually))
(progress target (when predicate) (within_steps bound))
```

Bind the target, predicate and any bound at [issuance](specifications.md#which-version-applies). Require the boolean predicate defined for every typed input. Require the bound of type `integer` defined and nonnegative on selected admitted inputs. Use only original arguments and total specification expressions. An implementation cannot narrow the selection or replace the progress clause with a hint.

| Claim | Required evidence |
|---|---|
| Eventually finishes | Every run on the subset reaches a stop after finitely many steps. A well-founded rank decreasing on each next is sufficient. |
| Finishes within `B(x)` steps | Check an exact nonnegative bound and cover **the final stop**. A remaining-step bound is positive at each active state, at most `B(x)` initially and decreases by at least one at each next. |

These claims assume the driver continues granting steps. An infinite sequence of zero grants supplies no progress. Prove scheduling, work and latency separately. A checked witness may establish completion on one input. A repeated full logical state in an unfinished deterministic run establishes divergence on that input. Failure to find a cycle establishes neither property. A missing proof of a required bound leaves it `unknown`.

At `within`, a caller may use the guarantee in the `some` arm. To exclude the `none` arm, establish a completion bound covered by this allowance, or prove the concrete prefix stops. Eventual completion alone cannot exclude a pause at any particular cutoff. Record the exact implementation dependencies of a step bound even when the conditional result guarantee is unchanged.

An agent cannot replace an ordinary function with an open computation to escape its termination obligation. Keep the ordinary interface or obtain an authorized new interface. A `within` wrapper must prove its own contract, including any required answer on exhaustion.

## Checkpoints and cancellation

Generate private pure routines for initialization and bounded advancement. They can pass ordinary data directly between them. A standalone runner can retain that data across requests without a message queue. The public driver owns the checkpoint. Give the caller a handle to that job and its current revision. Neither a handle nor a checkpoint is an ordinary Apace argument, an encodable [foreign value](foreign.md#a-first-value-encoding) or a capability to perform another operation.

Pin the resolved source snapshot and [package selection](packages.md#one-root-lock), function ID, ordered type and behavior bindings, step rules, original inputs and current state. Keep the code and layout needed to read the state. The implementation can erase data proved unnecessary for future computation, checking and required diagnostics. A checkpoint never consists of a live thread, machine stack, local block number or callback address.

- Serialize operations on each job. Claim a ready revision once before advancing. A pause publishes a fresh revision, even at zero allowance. Reject busy, stale, unrelated and already consumed handles without stepping. Never reuse an identity while an old handle could match.
- After initialization, `cancel(job)` targets the job under its owner's authority. At rest it retires the checkpoint immediately. While advancing, order the request with the next step claim. A claimed step finishes. A stop or fault in that step wins. After a next, honor a pending cancellation before claiming more work or publishing another pause. If a pause was already published, cancellation retires that ready revision.
- Report cancellation to the driver. Produce no program answer. Release retained resources once, respecting any remaining observers. A late request against completed work is too late. Include cleanup in cancellation costs. A driver abandoning `within` abandons its enclosing execution too.

The application cannot roll back an external operation by dropping a search. If a service offers cancellation to a client, preserve its [admission and cancellation contract](concurrency.md#cancellation-and-upgrades). A service may evaluate `within` in a pure phase. To retain a search across dispatches, a deployment can schedule the generated bounded driver with its own state and admission rules. Publishing its result or asking an external scheduler to start work still requires the appropriate declared interface. No service, grant or background execution is implicit in `iterate`.

## Time and storage

A logical step can traverse a whole tree. A step count alone gives no bound in instructions or milliseconds. Account separately for initialization, one step, a whole advance, retention between advances and the job's lifetime. Include requirements, helper calls, result checks, saving, restoring and discarding state. Many pauses may dominate execution cost.

Under the [source counting rules](resources.md#source), charge one body entry when initialization begins and one iteration for each outer step begun, including the stopping step. Nested loops and callees still contribute their own counts. A pause and resume add no source entry. Measure driver overhead under the target model. To budget an advance of at most `n` steps, a conservative work bound is its fixed overhead plus `n` times a uniform step bound plus the larger of publication and pause costs. Peak storage needs a separate lifetime argument.

Use the existing [ownership rules](dynamic-ownership.md#checking-ownership). Before either transfer, finish nested calls, join parallel arms, close loans and discharge all local owners. Freeze anything that must survive. Retain the entire backing of surviving slices unless safely compacted. Cover the overlap of old and new states. Include deferred reclamation, outstanding checkpoints and overlapping generations in the deployment peak.

For a job promised arbitrary further advances, prove a storage invariant over every reachable prefix. A finite run can instead be admitted under an explicit total allowance covering the retained checkpoint. Reserve before claiming the next request. If an optional extension cannot be admitted, leave the current revision usable under its original terms. Never substitute `paused`, `none` or cancellation for a broken reservation. A finite contract must cover holding and discarding its last checkpoint too.

For responsive cancellation require a checked maximum between driver polls, including initialization and any indivisible helper. If it is too large, split the algorithm into smaller steps or prove a finer native implementation. Internal scheduling points must preserve the same logical steps, diagnostic order and cancellation decisions. There is no automatic suspension inside an arbitrary pure call.

## Preserving a computation

The issuer protects the calling mode, signature, input domain, allowed final answers and progress obligations. The first profile uses [exact preservation](changes.md#what-preservation-means) for resumable exports. For every admitted input and every finite step count, both versions must still be unfinished or both must have finished with the same value. Compare the allowed final result sets independently. Keep all issued completion bounds. An infinite delay cannot replace a formerly reachable answer.

Step counts are observable through both the driver and `within`. A new algorithm that finds the same answer one step earlier can change a client's branch. Optimizing the machine work inside a step is normally transparent. To change a protected stepping rule, issue a versioned interface or explicitly authorize the altered observations and recheck every affected caller. An ordinary wrapper can have its own preservation rule.

A sufficient proof relates the two private states. Show that initialization establishes the relation and each related pair takes one step to either matching stops or related successors. This covers all finite prefixes, including runs that never stop. Different state layouts are fine. A failed proposed relation is a failed proof attempt. Return a counterexample only with a reachable input and differing observation. Cache proofs by the bodies, state shapes, invariants, formulas, closed bindings and progress assumptions used.

Keep existing jobs on their original code by default. Replacing an active job requires an authorized [handover](changes.md#beyond-a-source-change) at a ready checkpoint. Prove a mapping into a related state for the **remaining** computation. Preserve original inputs, consumed work, commitments, pending cancellation and remaining allowances. Check current ownership and capacity, then publish the replacement and invalidate the old revision together. A failed transfer leaves the old owner able to continue.

## First implementation

1. Extend the general reader, graph checks and reference evaluator. Derive the initializer and single-step proof goals. Test both open and terminating cases.
2. Lower one advance to a [bounded loop](execution.md#bounded-iteration) with an unsigned remaining allowance. Check for zero before decrementing. Return the new state or result to the driver. Lower `within` through the same path and discard the state on exhaustion.
3. Compare reference and native traces over different partitions. Add checked storage reuse, cancellation and live transfer independently. Recheck the [worked cases](resumable-examples.md) before using the feature in the tools.

Keep [compiler B](../compiler/readme.md) unchanged. This design leaves unrestricted recursive suspension, general continuation values, persistent checkpoint formats and recovery after a host crash for later work.
