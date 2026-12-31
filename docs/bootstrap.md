# Apace 0 · Bootstrapping the compiler

For development, use the [revision 0 seed](../bootstrap/seed/0/readme.md) and [Linux x86-64 rebuild instructions](../bootstrap/seed/0/rebuild.md). The saved expander image and planner plan let us reproduce both tools from the pinned sources without Python. We accept the original Python tooling in their ancestry. The [trust record](../bootstrap/seed/0/readme.md#what-the-first-build-trusts) describes the remaining assumptions.

Independent reconstruction remains a longer-term goal of the [compiler architecture](compiler.md). That route would hand-encode the template expander and audit the first planner plan. It can be developed separately while the provisional pair builds the [next compiler revision](bootstrap-stages.md#the-first-compiler-revision). Every maintained compiler, checker, linker, evaluator, test and build program starts as Apace source.

Revision 0 keeps its [input grammar](bootstrap-profile.md), [instruction templates](bootstrap-emitter.md), [executable format](bootstrap-target.md) and contract checks. The change is how we obtain the first translator. Later compiler revisions can use more of the language without expanding the hand-written program.

## The initial trust

The development build uses the generated `X` image in place of `S` and a candidate for `H`. The table below describes the eventual independent route. Its two root artifacts still require separate review.

Split the first translator `T` into two ordinary Apace programs with a [native emission plan](bootstrap-plan.md) between them.

| Input | Role |
|---|---|
| `P` | [Planner source](../bootstrap/planner.apace). Checks the canonical stream, assigns storage and selects template rows with targets expressed as row numbers. See the [loop and staging rules](../bootstrap/planner.md#bounded-loops). |
| `X` | [Expander source](../bootstrap/expander.apace). Reads those rows, resolves byte offsets and writes the complete Linux x86-64 executable. See the [image checks](../bootstrap/readme.md#checks). |
| `S` | Hand encoding of `X` and its adapter, including all template data. Its only input language is the plan format. |
| `H` | Reviewed first plan for `P`, derived from its source. This is exactly what the rebuilt planner must emit on its own source. |

`S(H)` gives the first native planner. This removes Apace parsing, type checking, scratch allocation and code selection from the hand-written x86-64 program. It leaves real work in `H`. A malicious plan could change which checks run or which bytes are written. **The initial build trusts both `S` and `H`.** Include template constants, adapters, padding, manual fixups and every plan row in the audit. No prebuilt copy of the planner belongs inside `S`.

Ship the exact sources, target and subset rules, limits, expected outputs, failure cases and ordered build recipe together. Include a byte listing from `X` to `S` and a [worksheet from `P` to `H`](bootstrap-plan.md#deriving-the-first-plan). A person must be able to reconstruct both without an installed Apace tool, external assembler, VM or build service. Freeze the pair together only after measuring it. Changing either requires a versioned review and a clean reconstruction.

### Why expand templates

Hand-encoding the complete translator requires reviewing a native implementation of the language front end. A small bytecode interpreter would also require an initial compiler program in bytecode and a way to audit its correspondence to source. Our current target already specifies every instruction sequence. Expanding those sequences once lets us run the planner natively and use the existing executable as an independent byte target.

The tradeoff is a second process, an intermediate file and a potentially large initial plan. The [measurements](bootstrap-cases.md#what-the-plan-costs) establish feasibility for small examples only. Compare manual work and total trusted input on the real sources before committing to this route. A matching rebuild alone cannot expose a consistently reproduced bug.

Anyone with a provisional native build of the first compiler can start the [agent edit experiment](bootstrap-stages.md#first-agent-edit) while the root inputs are being audited. Keep those results separate from the clean reconstruction. The official route must still work with every provisional artifact removed.

## A bounded host interface

Start with a single pure export named `run`. For each program fix two array lengths `N` and `M` as decimal constants in its signature. The following is schematic.

```text
run(input: array u8 N, used: u32)
    → pair u8 (pair (array u8 M) u32)
```

The result contains a status, output storage and the number of meaningful bytes. The input prefix contains one complete request. For `P` the exchange is source to plan. For `X` and `S` it is plan to executable. A checker can receive a bounded bundle and return a decision. A valid decision such as `rejected` or `unknown` is a successful response from the checker. The driver must read the decision before it can act.

The platform adapter performs only the following exchange.

1. Read until end of input, allowing short reads. At exactly `N` bytes check for end or an extra byte. Refuse excess input. Zero unused storage and set `used` to the actual length.
2. Call `run` once. Establish the declared entry requirement. Check the returned length against `M` before exposing any bytes.
3. On status zero, write exactly the result prefix to the output stream. On any other status, write the diagnostic prefix only to the diagnostic stream and report failure. Complete short writes or fail. Emit no other bytes on the output stream.
4. The invoking host captures output privately. Publish only after a successful exit, complete capture and the checks appropriate to this step. Discard a partial image on any failure.

The host supplies the streams and runs one process per exchange. Capture the complete plan privately and check success before starting expansion. A failed planner returns the [original source diagnostic](bootstrap-profile.md#limits-and-diagnostics) and never invokes the expander. Discard intermediate and final prefixes on a failed exchange. File selection, replacing a tool and starting another process stay outside the translated function.

Distinguish invalid source, an unsupported feature, a capacity limit, an execution fault and a host failure. Include the first relevant source offset or exhausted table when known. Never truncate input, accept a partial record or treat tool exhaustion as a successful check.

## The translator subset

Use a restricted profile of [Apace 0](execution.md). The profile limits which existing programs `T` can translate. It adds no source forms, implicit casts or alternate arithmetic. The following table summarizes the [exact grammar and limits](bootstrap-profile.md).

| Area | First translator accepts |
|---|---|
| Files | One [canonical stream](graph.md#text-in-git), one version header, all four parts per definition, one export with the interface above |
| Calls | Direct `use` bindings to earlier definitions in ascending ID order. Choose the IDs of these first tools accordingly. |
| Storage | `bool`, `u8`, `u32`, pairs and fixed arrays of `u8` or `u32` |
| Expressions | Literals, names, `let`, `if`, calls, pair construction and projections, `fill`, `at` and `put` |
| Operations | Checked `add`, `sub` and `mul`, scalar `eq`, `le`, `gt`, `and`, `or` and `not` |
| Iteration | `loop` over `range` with explicit state, `next`, `stop` and `finish` |
| Contracts | `require` and `ensure` over the same pure value operations, without calls or loops. Check them at invocation. |

Earlier targets let the emitter process definitions in order after checking the stream. This is a bootstrap restriction. The ordinary compiler collects all signatures first and accepts arbitrary acyclic ID order. A valid program using an unsupported form gets a profile diagnostic. Use the full reader to diagnose general Apace syntax.

Keep `P`, `X` and the first compiler revision in canonical form in the reconstruction inputs. Check ID order and byte counts directly. Afterward the general compiler can verify that each stream is the exact serialization of its source graph.

Use bounded cursors, explicit work stacks and flat tables for `P`. Index into the input for spellings. Resolve names, check arities and both arms of every branch, and apply the [slot rules](bootstrap-emitter.md#planning-a-function). Count rows and native bytes before finalizing the plan. Give `X` only the work specified in the [expansion passes](bootstrap-plan.md#expansion).

Both programs must fit the same source profile. Carry table arrays, counters and cursors in pairs. Check remaining capacity before each advance. A loop can count through a byte into a `u32` or through a proven value at most 255 into a byte. Use descending decimal weights for plan numbers and [binary weights](compiler-examples.md#writing-a-word) for image words until a later compiler can translate explicit bit operations.

An immutable array update inside the translation loop must be practical. The [loop emitter](bootstrap-emitter.md#bounded-loops) stages all reads before updating selected state components in place. Otherwise preserve the old value. Check the [alias cases](compiler-examples.md#carrying-an-array-through-a-loop) and count full copies on the actual translator before expanding the profile.

## Rebuilding from the seed

Use the [tested development recipe](../bootstrap/seed/0/rebuild.md) for the saved inputs. The following comparisons specify the independent route once `S` and `H` are available.

Write `image(input)` for one fresh invocation on the recorded bytes, retaining only a complete successful output. `Ti(Y)` abbreviates `Xi(Pi(Y))` with the intermediate plan checked as a separate artifact. Numeric suffixes identify built images. Unsuffixed program letters identify source streams. `S` and `H` are the two supplied root artifacts.

### Recover the translator

```text
P0 = S(H)
require P0(P) == H
G  = P0(X)
X0 = S(G)
require X0(H) == P0
require X0(G) == X0

P1 = X0(P0(P))
X1 = X0(P0(X))
require P1 == P0
require X1 == X0
require P1(P) == H
require P1(X) == G
```

`G` is the generated plan of the expander. The compact hand encoding `S` can differ from `X0`. Both must expand the same plans to identical outputs. Before first use, check the supplied inputs and exercise `S` on the [saved reversal plan](fixtures/reverse.plan) and malformed plans. Exercise each planner on the [source](fixtures/reverse.apace), require the saved plan and replay a missing-target mutation. Exercise every expander on that plan and require the [full image](fixtures/reverse.hex). Stop at the first mismatch.

### Grow the compiler

Use `B` for the first revision of the compiler, written in revision 0. It accepts a [small extension for writing the tools](bootstrap-stages.md#the-first-compiler-revision). Keep the initial sources of `C`, `K` and `R` within that extension. The programs they process can use features beyond those in their own sources.

| Source | Responsibility |
|---|---|
| `B` | First compiler revision with whole-stream resolution, practical table access and integer operations |
| `C` | General compiler with the project reader, typed blocks and baseline native backend |
| `K` | Separate checker that reconstructs the claims and checks the evidence it supports |
| `R` | Reference evaluator for the same supported language version |

```text
B0 = T1(B)
B1 = B0(B)
B2 = B1(B)
require B1 == B2

C0 = B2(C)       K0 = B2(K)       R0 = B2(R)
C1 = C0(C)       K1 = C0(K)       R1 = C0(R)
C2 = C1(C)       K2 = C1(K)       R2 = C1(R)
require C1 == C2
require K1 == K2
require R1 == R2
```

The [current C build](../compiler/c/readme.md#reproduce-the-build) expands the Linux `C0 = B2(C)` step into two compilations. B2 builds a capacity-only revision of B, which reproduces itself and then builds C0. Keep the intermediate source and image for replay.

The first build of each source may use a different backend. Require identical output bytes when running two builds of the **same compiler source** on identical inputs with the same settings. The images of successive compiler revisions can differ. Keep the bounded `run` interface throughout and canonical stream mode in every compiler. The [stage tests](bootstrap-stages.md#what-each-build-must-demonstrate) distinguish checks needed to continue the reconstruction from those needed for release.

Each equality compares **all bytes**. Start with empty caches. Pin the compiler options, target, adapter, input lengths and source bytes before invoking each tool. A shortened file can still be a valid program. Run the stage's smoke tests before using its output. Stop on a mismatch, preserve both artifacts and report the first differing row or byte and its source mapping when available.

Rebuild both `P` and `X` with `B2` and again with `C2`. Each rebuilt planner must regenerate `H` and `G`. Each rebuilt expander must turn them into `P1` and `X1`. Repeat the recipe from a second clean checkout with different paths and job order. Keep the recipe executable by hand even when `apace bootstrap` becomes available.

## Checking the tools themselves

The first translator can establish syntax, types and runtime checks for individual invocations. It cannot establish every universal claim. Mark every output of the reconstruction as a bootstrap artifact until separately qualified. Keep it isolated from normal publication, release and live authority.

Set the expected source snapshots, rules, task and evidence outside the programs being checked. Have `K0` and `K2` separately read those inputs and check `P`, `X`, `B`, `C`, `K` and `R`. Include the checker's own source. Compare required claims and verdicts, replay deliberately invalid evidence and run the [native cases](compiler-examples.md#checking-the-first-backend). Record unsupported or unresolved obligations. Two builds of the same checker still share its source and much of its ancestry. Source checks cannot validate the hand encoding or initial plan by themselves.

Keep three conclusions distinct.

- **Self-hosting** requires that the compiler can compile its own source into a working compiler.
- **Reproducibility** requires the specified byte comparisons and clean reconstructions.
- **Release** requires the [source decision and target evidence](verification.md#scope-of-a-decision), with the remaining trust explicitly recorded. No self-build can waive a failed or unresolved requirement.

The bootstrap artifacts let us develop the checker before it can verify all of its own implementation. There is no user-selectable shortcut from bootstrap status to an accepted revision. If the checker cannot yet justify the compiler's ordinary safety claims, improve the checker, supply evidence or simplify the compiler. Keep the project at the demonstrated milestone.

## Growing past the first profile

Before freezing `S` and `H`, measure source bytes, plan rows and bytes, maximum nesting, table occupancy, image size, working space, copy traffic and peak call frames for every first-generation program. Publish limits with headroom and test each limit and one beyond it. The planner must fit while planning itself and the expander. The expander must fit while expanding both plans.

Measure the manual work separately. Include the time to derive and audit `H`, rebuild `S` and diagnose a planted error. If the full route is impractical, revise the profile or the boundary before freezing the seed. A smaller native binary on its own is insufficient.

Afterward, make each new compiler readable by its predecessor. First implement and test a feature using the old profile. Rebuild and compare. Only then use it in the toolchain's own source. Use the same sequence to increase input capacity while the larger translator's source still fits the previous reader. Retain the intermediate sources, settings and evidence needed to traverse each step.

Use a previously qualified compiler for daily builds. Keep the seed, the reconstruction inputs and a known working release outside disposable caches. On failure, keep the working version selected. A clean reconstruction must still be possible after deleting every derived index and object.
