# Apace 0 · Compiler architecture

Design draft. The [bootstrap process](bootstrap.md) builds the first tools from source. The [compiler cases](compiler-examples.md) specify what to observe at each boundary. The [stage boundaries](bootstrap-stages.md) specify when each language feature becomes usable in the tools themselves.

**Make the compiler Apace's first application.** A person with a checkout should be able to build and check it offline. An agent changing one function should usually pay for checking that function and the facts that changed around it. Both use the same language rules.

**Aim to spend no runtime work rechecking a fact already established for this execution.** For example, validate a sorted input when it arrives. Carry that fact into each search and its recursive calls while the input remains unchanged. The [same search](compiler-examples.md#one-validation-for-many-searches) can then read just the pivots. The compiler must account for every [check it removes or keeps](#removing-runtime-checks).

## Programs and authority

Keep four responsibilities separate. Implement the maintained tools, build logic and tests in Apace. The first implementation can package the driver and native compiler together.

| Program | Input | Output |
|---|---|---|
| Driver | Explicit source files, task, requested action and build settings | Resolved work, diagnostics and proposed artifacts |
| Checker | Expected snapshots, task, policy, rules and optional evidence | Required claims, checked results and remaining obligations |
| Reference evaluator | A source snapshot, entry ID, type arguments, behavior bindings, inputs and any modeled answers | A value, outside-domain result, fault or interaction trace |
| Native compiler and linker | One snapshot, selected roots, target, settings and selected verification evidence | Native image, layout, resource requirements, source map and check report |

The driver can propose proofs and choose work order. The checker runs as a separate program. It reads source, reconstructs bindings and derives obligations independently. It never trusts a compiler-supplied list of changed functions, typed blocks or assertions about emitted code. The checker needs its own small evaluator for replay. Keep the conformance runner able to evaluate source without using the native lowering path.

Record shared code in the trusted implementation. A common defect in a reader, arithmetic routine or the compiler used to build both tools can make them agree on a wrong result. Keep [independent test oracles](compiler-examples.md#checking-the-first-backend) for the first programs.

The host provides explicit inputs and receives results. It controls publication, file access and execution. A compiler process can produce bytes without authority to advance the accepted head, replace a tool or start the image.

## From source to a decision

1. **Read.** Tokenize each declared file, validate the version and parse complete records. Keep byte ranges for diagnostics. For a packaged project, [check the lock and imports](packages.md#checking-a-locked-build). Build the [canonical snapshot](graph.md#text-in-git). Reject duplicate definition IDs across the snapshot and duplicate export names within a package. Include every record, even an unreachable private one.
2. **Resolve.** Collect type shapes, parameter lists and signatures before checking calls. Check [generic definitions](generics.md#checking-a-definition) with abstract parameters and each reference with its recorded substitution. Resolve `apply` to specifications or model parameters and `reapply` to named specifications. Include [behavior targets](behavior.md#graph-execution-and-builds) in the corresponding graphs before checking cycles. Reject cycles between explicit type IDs. Identify [recursive groups](recursion.md#finding-a-group) separately in the executable and specification graphs. Bind each `use` by ID, resolve locals to dense slots and build forward and reverse edges. Resolve [local type constraints](types.md#local-type-checking), then check call cycles, ownership and slot rules. Check every arm of a branch or match.
3. **Evaluate and check.** Interpret typed source for individual runs. Separately derive the [required claims](verification.md#deriving-the-required-claims) for this decision. Try existing evidence, local deductions and bounded searches. Send unresolved goals with their available facts to the agent.
4. **Publish a source decision.** Apply the [change rules](changes.md#from-focus-to-acceptance) to the actual candidate and current head. Recheck the task and authority when publishing. Head movement can change the comparison even if source files in focus still match.

Code generation can run on a structurally valid draft for diagnosis. Keep draft outputs isolated and identify their exact snapshot and unresolved checks. A successful build never implies acceptance. An ordinary check can finish without generating machine code. A task requiring native evidence must wait for that evidence.

## From a function to native code

Use the [three representations](graph.md#what-lives-in-the-graph) already defined. Persist the source graph, lower one body at a time and derive dependencies as work runs. A compiler release can replace the block format without migrating anyone's source.

### Lowering

For [generic code](generics.md#from-source-to-concrete-code), derive the concrete instances reachable from the selected roots. Retain type arguments and behavior bindings in the mapping back to source. Register all signatures in a recursive group before lowering its bodies. Compute layouts and costs for each instance.

Translate typed expressions to [blocks with parameters](execution.md#from-expressions-to-native-code). Start with explicit contract checks, bounds checks, arithmetic faults and calls. Keep each check's source path, success condition and failure action. Keep the work used only to evaluate a contract distinct from the work needed to compute the result. Lower `if` and short-circuit operations to edges. A loop header receives the cursor and carried values. Each incoming edge supplies all its arguments before any destination is overwritten.

Validate every block before emission. Require a terminator, consistent incoming types, available operands, a bounded origin for each back edge and the ownership state expected at each join. Preserve the reference order of possible faults. Use temporary slots to break cycles in simultaneous assignments.

Keep the first backend simple. Assign fixed slots, select instructions directly and emit a relocation for each unresolved call or data reference. Execute pure `par` arms in order initially. Add register allocation, inlining and parallel execution independently once each can pass the same tests.

### Storage and calls

Start with a private calling convention shared by the generated code and its entry adapter. Pass read-only argument storage and a distinct result destination. Lay out scalars, option tags and pair fields by a versioned target description. Arrays have fixed extents. Check alignment, all size and offset calculations, maximum live temporaries and the deepest call path before emitting an image. A loop reuses its frame. Report insufficient target space as a build limitation.

For [target resource bounds](resources.md#target-and-protocol), account for emitted code, retained checks and runtime providers. Record the model, units, coverage and assumptions with each cost. Recheck a transformed path when its implementation changes.

For [recursive execution](recursion.md#execution-costs-and-changes), bound simultaneous frames, retained data and total work separately over the admitted deployment inputs. Include recursive formulas in executable checks. Give inductive children a finite representation with checked lifetimes. Validate input references and reject cyclic values before traversal.

An absent option has no readable payload. Compare values by their language semantics and initialize all externally visible bytes. For large values, pass storage by reference when the original remains observable and unchanged. Reuse a slot only after proving the old value is dead. Preserve [entry contents](memory.md#private-calls-and-contracts) needed by diagnostics and contracts. Later, lower buffers and views to bounded ranges and erase checked ownership identities.

Generate [foreign entry adapters](foreign.md#calling-a-pure-export) from closed signatures and pinned boundary descriptions. The adapter establishes representation, deployment limits and entry requirements in the protocol's order, before entering code that relies on them. A checked entry can call the same internal implementation as a verified caller. Cover every route to that implementation. Expose only the adapter at the foreign boundary. Apply the [check removal rules](#removing-runtime-checks) separately at each boundary.

For [declared types](types.md#giving-a-type-an-identity), track field offsets, tag encodings, payload layouts and element strides with the target version. Validate tags and sequence extents at the adapter. Read only the active payload. For slices, plan backing storage and its lifetime as well as the descriptor. Include the retained storage in budgets for saved values and messages.

For retained contract checks, derive lower and upper bounds for [mathematical expressions](specifications.md#cost-and-bootstrap) at each application from operand ranges and source lengths, including intermediate results. Allocate enough words for the bounds or report a target limitation. For example, the planner must compare 256 with 255 on input `255, 255, 1` before deciding to refuse the write. Narrowing that sum to a byte would change the branch. A removed formula needs no execution storage. Its proof still uses exact arithmetic.

### Emission and linking

Resolve the [execution environment](environments.md#resolving-a-build) for the selected roots. Keep target layout, host protocols, runtime providers and deployment limits separately versioned. Record the requirements of the chosen lowering. For [native imports](foreign.md#native-providers-and-trust), check the selected symbols, complete signatures, provider identities and required guarantees. Live grants are supplied only at activation.

The first target is a [Linux-hosted x86-64 executable](bootstrap-target.md). Generate the instructions, constant data, layout and executable headers in Apace. Keep the target description, host adapter and code generator separate so the same source can later be built for a freestanding environment. The bootstrap requires no external assembler, linker, optimizer, language runtime or solver. The initial [template plan](bootstrap-plan.md) is a reconstruction format. Later compilers emit native code directly without launching the expander.

An object contains its definition ID, concrete type arguments, resolved behavior bindings, calling convention, code and data, symbolic references with their widths and addends, storage costs and a separate diagnostic map. Leave final addresses to the linker. A label or persistent ID has no role in ordinary arithmetic or call dispatch.

Select the requested roots and their reachable definitions after whole-snapshot validation. Include the required entry and runtime code. Lay out sections and definitions in a specified order, resolve every reference and check each displacement before writing bytes. Reject missing and incompatible targets, overlapping sections and out-of-range fixups. A changed callee size may require relinking an unchanged caller's object.

For [turns](effects.md#declaring-a-turn), lower an issue to a request, saved ordinary values and a resume identity in the pinned snapshot. Give the runtime the slot and protocol requirements. Only the host binds resources. For [services](concurrency.md#service-instances), include the deployment plan, commit functions and reachable resume entries. Keep queue state and live grants out of the image. These extensions follow the pure backend.

## Removing runtime checks

Use the same source semantics for every build. The [reference evaluator](execution.md#what-a-call-means) executes requirements and guarantees. Keep a diagnostic lowering that does the same, including on isolated drafts. It must reproduce the first fault, its location and the effects that precede it. For an optimized build, start from that explicit behavior and remove redundant work before allocating storage for it. The bootstrap profile stays unchanged.

### Which facts are available

| Operation | What permits removal | What still matters at runtime |
|---|---|---|
| Internal `require` | All incoming calls establish it on their actual arguments. A specialized copy can use just its own callers. | An unchecked external input must still pass admission. |
| `ensure` | The implementation establishes the defined guarantee on every return, including each legal reply. | Compute the actual answer and preserve every required request. |
| Index, arithmetic, conversion or shift | The operands at this use satisfy the operation's exact conditions on every reaching path. | Keep a guard wherever the target cannot justify removing it. |
| Ownership, loans and termination | Static rules establish valid use and descent. No per-step proof objects or rank tests are needed. | Storage, reclamation and any requested work limits have their own implementation. |
| Foreign data and protocol replies | Earlier validation covers the same stable value, schema and operation. | Validate each new untrusted input or completion and preserve rejection order. |
| Live authority and capacity | A reservation can cover use within its recorded extent and lifetime. | Enforce revocation, generations, admission and quotas at their [required transitions](effects.md#dispatch-and-settlement). |

Distinguish a redundant fault check from a decision the program makes. In [`read_u32_le`](compiler-examples.md#one-range-test-for-four-bytes), testing for four available bytes selects `none` or a word. Keep that choice for arbitrary input. Its success can justify all four accesses. A caller proving that the bytes are present can specialize the choice away too. A proof that the reader is safe for every input alone cannot do that.

### From a source fact to a native operation

1. **Identify the obligation.** The checker reconstructs the source claim from the [typed path and premises](verification.md#evidence-and-replay). Give the compiler a reference to its checked statement, assumptions, coverage and dependencies. Reuse that result for matching sites. A label, an agent's hint or a successful test run cannot supply a premise.
2. **Bind the use.** Record the concrete type and behavior arguments, call or inline path, branch, loop state and mapping from source values to block operands. Establish the claim on every incoming path that can execute the operation. At a join keep only shared facts or prove each path separately. Reestablish loop facts on entry and every back edge. An instruction moved before a guard loses the guard's success fact.
3. **Justify the change.** Show the failure edge is unreachable or the entire check is covered by an established contract. Preserve evaluation of arguments, prior faults, ordinary results, staged writes and observable interactions. Erase a contract's private computation only when it is defined and true on the covered executions. Keep any computation shared with the body. Never use the check being removed as its own premise.
4. **Check the target.** Relate each transformed operation to the selected representation and actual instructions. Validate widths, address arithmetic, extent, alignment, lifetime and access permissions. A source proof for a byte load cannot authorize a wider speculative load. Recheck after further transformations, layout and linking wherever the mapping depends on them.

Keep a replayable record of the original check, cited claims, substitution, covered paths, transformation and resulting code or enclosing removal. The checker independently derives the expected checks from the source and pinned lowering rules. It validates the correspondence even if the compiler reports zero remaining checks. This local evidence covers only the stated transformation. The [release decision](verification.md#scope-of-a-decision) still needs evidence for the selected artifact.

Start with two rewrites. For an established predicate, replace the branch to success or failure with a jump to success, preserving operand evaluation. For a proved contract, bypass the entire region used only by that contract. Delete unused temporaries and recompute storage after these choices. Keep the checked version for unsupported rewrites.

Facts follow values and their lifetimes. A sorted slice stays sorted across calls that preserve its contents. The same address after a write or reuse proves nothing about the new contents. A successful reply check belongs to that operation. A saved proof about a slot's declared limit cannot tell the dispatcher that a grant is still live.

### When evidence is missing

| Situation | Decision |
|---|---|
| A mandatory source claim is `unknown` or `refuted` | Keep the source verdict. A checked diagnostic run can aid repair. It cannot authorize publication. |
| Source claims hold, but the proposed removal lacks evidence | While selecting a build, retain the check or choose a simpler verified lowering. Recompute storage, costs and all applicable target obligations. |
| The retained check cannot fit or violates a required budget | Report the target limitation or failed budget. Do not silently omit the check or claim the build fits. |
| Replay cannot justify a removal in a selected artifact | Withhold qualification for that artifact. Rebuilding with the guard produces a separate candidate. |

An optional optimization may be skipped within the build's search budget. It requires no user decision. Once selected, every removal needs its justification. A quick source check never waits for optional native optimization work.

### What the build reports

Return a short summary with details available per site alongside the image. Identify the snapshot, roots, concrete bindings, build policy, target and artifact. Give each check an origin in the explicit lowering, before optimization. Use the definition revision, part, expression path and check kind, or the adapter or target rule and operation for generated checks. Keep these identities local to the build.

- Count each original site once. Mark it `eliminated` only if no copy still checks it. Otherwise mark it `retained`. Show the outcome of each copy, including checks moved to an adapter or enforced by a shared guard. A check inside an erased contract cites the enclosing removal. Count new guards with no original site separately as `introduced`.
- For each removal give the evidence and scope. For each retained or introduced check give the enforcing operation and reason, such as `boundary`, `diagnostic`, `policy` or `missing_evidence`. For the last case include the smallest open goal and available facts. Group sites by common cause. Show ordinary result decisions separately from redundant checks.
- Keep site counts, [reference events](resources.md#source) and measured native costs separate. One site may run a million times. A removed check changes no `source_0` answer or budget. Recompute target costs on the actual emitted paths, including adapters and any checks moved to them.

Reconcile every original site with the resulting code, including cloned, merged and unreachable paths. Report incomplete coverage explicitly. A missing entry cannot count as an optimization. The [read example](compiler-examples.md#eliminating-a-repeated-read) shows the same call with and without a complete mapping.

## Reproducible builds

Define a build by its canonical snapshot, root set, language and target versions, compiler and adapter inputs, runtime, feature settings, optimization policy and any evidence used to specialize code. Pin dependencies explicitly. Retain the [root object, lock and selected objects](packages.md#one-root-lock) for a packaged build. Reject an unsupported combination before attempting a release.

Order functions by ID, then canonical type argument bytes, then canonical behavior binding bytes. Keep operand and binding order, number blocks by a fixed traversal and define tie breaks for layout and optimization. Zero padding. Exclude clocks, machine-local paths, cache order, worker completion order and random IDs. Collect completed work in stable order. If proof search changes which optimization is available, freeze the chosen facts and removal decisions as inputs or use the baseline code path. Replay that choice offline. Discovering another proof on a warm build cannot silently change a pinned image.

Keep the executable separate from the [APB build record](apb.md). Record the producing tool images, source, settings, inputs, checks, costs and output identity alongside it. Including the producing compiler's identity inside its own output could prevent a reproducible self-build. Compare complete executable bytes. A source map can refer to canonical definition paths and resolve local file offsets when displayed.

## Fast edits

Support a one-shot command from a clean checkout. An optional long-lived process can retain parsed parts, indexes and checked results across requests. Both paths must work offline. The command surface below describes intended behavior.

| Request | Work needed |
|---|---|
| `apace check` | Decide the requested source claims and report failures or missing evidence. |
| `apace build` | Produce the requested image, build record and [check report](#what-the-build-reports). Identify any draft explicitly. |
| `apace run` | Invoke a selected entry with explicit inputs and granted resources. |
| `apace test` | Run specified fixtures against the evaluator, native image or both. |
| `apace verify` | Independently replay supplied evidence against expected inputs. |
| `apace bootstrap` | Reconstruct and compare the tools using the recorded [build recipe](bootstrap.md#rebuilding-from-the-seed). |

These are conveniences for people. Give agents the same work through structured requests with snapshot-bound handles, replaceable parts, claim results and reasons for invalidation. A tool can request more context or resume an interrupted search. No prompt or model is needed to interpret a build.

Keep three kinds of reuse independent.

- **Source work.** Track parsed parts, incoming and outgoing calls, binding sets and graph queries, including absence. A new edge can create a cycle across unchanged bodies.
- **Evidence.** Only the checker can retain a trusted verdict. Validate the exact [claim dependencies](verification.md#incremental-checking) and applicable prerequisites before reuse.
- **Build products.** Key each object by the inputs actually used, including target layout, calling convention, inlined bodies and evidence used for check removal. Track a closed set of callers if a removal depends on it. A new entry can invalidate that removal in an unchanged helper. A different layout can invalidate a machine address proof while preserving the source bounds proof. Validate cached material against a trusted local record or rebuild. Link separately against current addresses, costs and selected roots.

Store reverse edges so an ordinary body edit starts with that part. Refresh affected queries, propagate changed answers and stop where the inputs used by downstream work still match. Validate the snapshot at the point of use. An incomplete file notification stream or inconsistent index requires reconciliation with source. The clean path remains the reference for every cached answer.

Bound disposable storage by bytes. Share identical immutable artifacts, retain a separate recovery set and permit deletion of every cache. Measure total storage including shared files, peak temporary space and retained growth over repeated edits.

## What must be measured

Use both the compiler checkout and a small service. Fix the machine, revision, workload, limits and settings. Include rejected edits. Measure command start through completed answer, plus cold startup, clean rebuild, a private body edit, a shared contract change, linking, peak memory and native runtime. Record work reused and why invalidated work ran.

Prioritize repeated contract traversals and duplicate reads before individual scalar guards. Compare the diagnostic and optimized builds on identical inputs. Check results and boundary behavior first. Measure executed checks, bytes read, storage retained only for contracts, code size and elapsed time. Record the extra build and replay cost. Use the [removal cases](compiler-examples.md#eliminating-a-repeated-read) to distinguish savings in a loop from work moved to entry.

The [warm target](graph.md#how-to-judge-the-design) is at least 95 of 100 representative private edits checked within 100 ms. Pending work misses. Repeat while adding unrelated definitions. Report time in reading, dependency validation, checking, code generation and linking separately, including any background work those edits trigger.

The first milestone is a reproducible native compiler with a separately runnable checker and reference evaluator. Record the actual supported language profile at each stage. A feature reaches release only after its source checks, evaluator behavior, native behavior and required evidence agree on the [conformance cases](compiler-examples.md).
