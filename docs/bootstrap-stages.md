# Apace 0 · Growing the first compiler

Design draft for the [reconstruction recipe](bootstrap.md#rebuilding-from-the-seed). The first translator pays for a clean reconstruction. An ordinary edit starts from a previously qualified native tool. No plan files, hand encodings or bootstrap rebuilds belong in that path.

## Source and supported inputs

A feature becomes available to tool authors one build after a compiler learns to translate it. Keep a manifest of the exact source, input language, capacities, adapter, settings and expected comparisons for each revision.

| Source | Written using | What a running image accepts |
|---|---|---|
| `P` | [Revision 0](bootstrap-profile.md) | One canonical revision 0 program, returning a template plan |
| `X` | Revision 0 | One [plan](bootstrap-plan.md), returning a native image |
| `B` | Revision 0 | Revision 0 and the small extension below, returning a native image directly |
| Initial `C` | Extension supported by `B` | All previous source forms plus the supported general language |
| Initial `K` and `R` | Extension supported by `B` | Bounded evidence bundles and evaluation requests respectively, with explicit supported features |

`B` is an early revision of the native compiler. Keep its source as a reconstruction input. The same implementation can grow into `C`. Neither the installation nor day-to-day edit checking needs a second maintained compiler in a host language.

The [first working C](../compiler/c/readme.md) shares one front end between Linux and macOS. It extends the B language profile with typed constants, array-length templates, [composite records, borrowed views and bulk updates](../compiler/c/readme.md#records-views-and-bulk-updates). The general language in the table remains a goal. A [capacity-only intermediate](../compiler/c/bridge.draft) lets the Linux build exceed B's original writable storage limit without changing the seed.

The [process target](../compiler/process/readme.md) shares C’s front end and lowering passes. When given a heap budget, it runs the [collection checker](../compiler/c/collections/readme.md) before object emission. Programs can then mix fixed-array views with vectors and frozen slices. The stream bootstrap can reproduce the compiler without dynamic allocation.

## The first compiler revision

The [B compiler and rebuild instructions](../compiler/readme.md) cover the profile below, including direct ELF output and read-only array parameters. The compiler builds from revision 0 and reproduces itself. The first [reference evaluator and checker](../verification/readme.md) use this profile to run the [planner cases](#first-agent-edit).

The proposed extension pays for three operations we expect to repeat throughout the toolchain. Read a large input from many helpers. Keep source locations and table entries in named fields. Encode and decode machine words. Use the [existing type rules](types.md) for every admitted form.

| Area | Additional support in `B` |
|---|---|
| Resolution | Collect signatures and type shapes before bodies. Keep records sorted in the canonical stream. Permit references to any ID of the right kind. Reject cycles, including unused edges. |
| Data | Named records of scalar `bool`, `u8` and `u32` fields, fixed arrays of such records, and options of scalars or these records. Existing pairs can carry these values. Keep the original `run` boundary. |
| Expressions | `make`, `field`, `some`, `none`, exhaustive option `match`, `len` on arrays, `fill`, `at` and `put` on the additional arrays. Allow `match` in loop steps and `as` for exact type annotations such as `(as (option u8) none)`. |
| Integers | Explicit `u8` literals, `convert` between the two unsigned widths, `div`, `rem`, `band`, `bor`, `bxor`, `bnot`, `shl` and `shr`. Keep wide literals explicit in tool sources. |
| Contracts | Check the supported pure expressions on entry and return. Keep calls and loops out of these predicates. Retain the original scalar equality restriction for this stage. |

This is an implementation milestone. A valid feature outside it produces an unsupported-feature diagnostic. Every revision 0 program must retain its meaning, including older locals whose spellings match new contextual forms. Keep the same input and output convention. Reject unsupported forms before emitting any image. While compiling `B` from revision 0, spell every wide literal explicitly and place callees before callers.

Assign a record consecutive four-byte slots in field order. For its arrays use the complete record stride. An option uses a four-byte tag, zero for absence and one for presence, followed by space for the payload. Zero absent storage. Read a payload only on its matching path. Check products, sums, alignment and total storage before committing an offset. A zero-length array evaluates its initializer. Keep the [loop staging rule](bootstrap-emitter.md#bounded-loops) for eligible whole-element updates. Construct all fields of a changed element before the first write.

For the first native tool sources, use an offset and length record into an immutable input array. A table can be an array of records with a separate used count. Use options for missing entries. The [word loop](type-examples.md#writing-a-word) can now extract bytes with shifts, masks and a checked conversion. Its **full guarantee** uses exact arithmetic and belongs to the later general language tests. Use the independently specified [five words](compiler-examples.md#writing-a-word) at this stage.

Introduce general variants, escaping slices, regions, typed loans, wider and signed arithmetic, contextual numeric inference and [reusable specifications](specifications.md) in subsequent revisions. These features have real uses. None is necessary to give a private helper an efficient read of an existing array. Support a feature in the reader, backend, reference evaluator and checker before relying on it in qualified tool sources. Give each additional self-hosting step the same predecessor and repeat-build checks.

### Reading without copying the file

Revision 0 [copies every argument](bootstrap-emitter.md#bindings-and-control). A 1,048,576-byte array passed to a private helper 1,024 times moves 1,073,741,824 bytes into parameter slots alone. A helper that receives a plan at its full 48 MiB capacity would make this even more expensive.

In `P`, `X` and the revision 0 source of `B`, keep full arrays in the outer pass. Read bytes there and pass scalars to helpers. Use a [chain of staged writes](bootstrap-emitter.md#staged-writes) on the exact state path to emit several bytes per step. For example, the [expander](../bootstrap/readme.md#elf-emission) emits a complete row this way. Passing the full array to a helper or starting a nested loop with it still copies the array. Check for an accidental full copy on a rare failure path too.

For images emitted by `B`, pass a direct fixed-array argument to a private helper as a read-only base address. Its length and element layout come from the signature. Keep the original `run` frame and host adapter. Keep pair and return values by value initially. Use the same rule for zero-length arrays, with no element access permitted.

1. Evaluate every argument in order into a stable caller slot or a reference to existing storage. A computed array needs backing until the call returns. Stage later nested calls before installing any parameters of the outer call.
2. Keep the backing live and unchanged through the callee's guarantee. Give the result separate storage. A `put` cannot overwrite borrowed data. If a required stable reference cannot be obtained, materialize a private copy and account for it.
3. Never store the reference in an ordinary value or return it. After the call, retain all storage still observed by the caller, its own guarantee or another pending argument. Reclaim only dead temporaries.

Measure the same 1,024 reads of an existing input with a scalar result. Require zero bytes of array payload copied for parameter passing on that path in `B` output. Count descriptor writes, any initial copy and all result copies separately. Also test a helper returning an updated array while the caller's guarantee reads the original. Optimizing the first case cannot change that answer.

## What each build must demonstrate

Use the [byte comparisons](bootstrap.md#rebuilding-from-the-seed) in addition to these tests. Check each image before using it to build dependents. Record the producing image and settings for each result.

| Stage | Required observations |
|---|---|
| `S`, `X0`, `X1` | Expand the saved plan to the exact ELF. Reject malformed rows and out-of-range destinations. Exercise partial input, output failure and the actual adapter on the declared host. |
| `P0`, `P1` | Regenerate the reversal plan and the root plan. Report the [reader failures](bootstrap-cases.md#reader-failures) before expansion. |
| `B0`, `B1`, `B2` | Compile the original and reordered reversal programs. Run all admitted streams and the negative fixtures. Check records, absent payloads, full-width shifts at the boundary, checked narrowing and the call-copy test. Compare compiler outputs for fixed inputs. |
| `C0`, `C1`, `C2` | Preserve earlier sources. Compare images and diagnostics on identical inputs and run [backend conformance](compiler-examples.md#checking-the-first-backend). Require each declared language extension to have positive and negative coverage. |
| `R0`, `R1`, `R2` | Match answers and first faults, including a skipped overflow and its executed counterpart. Check the native results against independent expectations too. |
| `K0`, `K1`, `K2` | Compare required claims and verdicts on the same bundles. Distinguish a valid proof, an invalid proof attempt, a real counterexample and insufficient evidence. |

### First agent edit

The [first implementation](../verification/readme.md#accepted-source) of `R` and `K` reads the [write planner](graph-examples.md#planning-a-write) as source. It handles options, short-circuit operations and exact sums of two bytes. That sum fits in `u32`. Never use that bound for arbitrary arithmetic. The checker validates one complete snapshot or compares two under exact public preservation outside any [issued repair cases](../verification/readme.md#intentional-changes). It reports unsupported guarantees as `unknown`. An [incremental session](../verification/readme.md#incremental-verification) reuses checks from the last accepted snapshot and reports which dependencies changed. The [authoring tool](../apps/author/readme.md#verify-a-bug-fix) checks both write permissions and requested behavior for planner repairs. Rebasing and publishing verified edits remain separate milestones.

For development, a proposed plan for `B` can be expanded directly using the same dictionary while the clean route is unfinished. Record its provenance and run the experiment in isolation. The official build takes `B` from source through `T1`. Compare the provisional plan with `P1(B)` and its expansion with `B0`. Investigate differences and repeat the edit experiment with the reconstructed tools before counting those results toward qualification. Never feed a provisional binary into the reconstruction.

Run [edits A and B](graph-examples.md#two-edits-against-the-same-snapshot) separately and in both orders. Each individual edit preserves the protected export. Together they violate a call requirement on `6, 3, 4`. Return the failing call and the changed premise to the agent. Repeat after discarding all indexes and proofs. Measure completed decisions, evidence reused, bytes copied and human interruptions. Compare warm edits with the [latency target](graph.md#how-to-judge-the-design). Time the clean reconstruction separately.

This first edit tests the agent workflow. Full release still requires the [tool checks](bootstrap.md#checking-the-tools-themselves), supported pure-language fixtures and target evidence. A provisional compiler, proof search result or repeated self-build cannot authorize a release.

## When to change the route

Start by writing the small plan reader and size pass of `X` in revision 0. Derive their rows, count the working slots and estimate the native transcription from an actual listing. Next measure a vertical slice of `P` from one source record to resolved rows. Preserve these costs separately from the fixed dictionary. Expand to the complete `P` and `X` before freezing any seed.

If `B` already fits comfortably and the new facilities buy little, measure building the next source in revision 0 directly. If the intermediate source exceeds its predecessor's limits, first produce a smaller revision that raises the relevant limit or supports just the next needed feature. Record that source and replay its rebuild. Never rely on a feature or larger buffer supplied only by the image currently being built.

Compare the work to derive, independently check and repair both root inputs against a direct transcription. A plan can take more space than optimized machine code. If its audit dominates the cost, revisit the division of work before hand-encoding a complete tool. Retain all intermediates used in the selected recipe, including any capacity-only revision.
