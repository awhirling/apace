# Check functions and refactors

`apace-author scalar` checks a function in a complete Apace program, including private helpers. With a second program it also checks that the function accepts the same inputs, permits the same results and returns the same answers.

[Build the authoring tool](../../apps/author/readme.md#build) first. Run these examples from the repository root.

```sh
a=apps/author/apace-author
inspect=apps/inspect/inspect.apace
"$a" scalar apps/author/author.apace digit
"$a" scalar "$inspect" permission
"$a" scalar "$inspect" fits
```

| Function | Inputs covered | What the check exercises |
|---|---:|---|
| `digit` | 256 | Byte comparisons and a boolean result |
| `permission` | 16,777,216 | Three bytes, a bit mask and a conditional |
| `fits` | 79,228,162,514,264,337,593,543,950,336 | Three 32-bit words and a guarded subtraction |

Each guarantee specifies the answer independently of the body. For example, `fits` checks a subtraction against an addition guarded against overflow. The checker proves they agree for every file length, offset and size.

## Check larger functions

For a single source, `prove`, `scalar` and `scalar --all` can retry an inconclusive check with [induction](induction/readme.md). The verifier can reason about a loop with a runtime bound, track repeated reads of an array and check a call graph one helper at a time. It runs locally in Apace and needs no external solver.

```sh
apps/author/apace-author prove verification/scalar/tests/induction.apace counted --json
```

Look for `"status":"established","method":"induction"`. The result identifies the source snapshot, target and checker. This method proves the claims without counting inputs. A literal `(ensure true)` still permits any result. For example, `counted` proves that every read is safe. The nearby `past_end` allows one extra iteration and remains unproved.

An inconclusive retry keeps the original diagnostic. The verifier leaves refutations and comparisons between two sources unchanged.

## Check structured values

Use `prove FILE TARGET [DRAFT] [--json]` for small fixed arrays, short reads from large byte arrays, nominal records, pairs and options in [Compiler C programs](../../compiler/c/readme.md). These examples check a complete stream entry, a nested array update, a record constructor and a four-byte read.

```sh
apps/author/apace-author prove docs/fixtures/reverse.apace reverse_input
apps/author/apace-author prove compiler/fixtures/borrow.apace main
apps/author/apace-author prove verification/scalar/checker.apace choice
apps/author/apace-author prove apps/inspect/inspect.apace word
```

The [driver](driver.draft) compiles the whole source. The [structured checker](product.draft) checks each reachable helper on its own domain. It can check the caller and helpers concurrently, and accepts the caller only after every required helper passes. When only the caller changes, both versions can share these proofs within the comparison. The checker compares the selected groups and the full canonical programs byte for byte, excluding only the selected function. A change to a record shape forces fresh helper checks. The [translation](project.draft) tracks the active branch, checks array indices and callee requirements, and evaluates discarded operands. This checks source behavior and makes no claim about generated instructions.

Loops can use `let`, `if`, `next` and `stop`. The checker expands up to 64 iterations for a known bound, including a fixed array length. It also recognizes a range variable guarded by `(le n 8)` or another literal cap up to 64. The loop must be the direct then branch of `if` or the right side of `and`, with that test first in the guard. See the [range examples](tests/ranges.apace).

When the guarantee is an expression or the check compares two versions, the scalar program takes both the inputs and an arbitrary prospective result. The guarantee must evaluate safely on every such result at an admitted input. For a comparison the scalar program distinguishes the actual answer, another permitted answer and a forbidden answer. Comparing these classifications checks both the returned value and the full set of permitted results. An absent option ignores its payload.

The scalar projection accepts eight parameters in total, including the prospective result. Each group of four adjacent bytes in an array occupies one word, low byte first. Other array elements, record fields, pair components and option tags and payloads take separate parameters in source order. Products have at most 64 components. The scalar worker's own limits still apply. The JSON `projection` contains the worker's counts and example **for these scalar parameters**, which can include several encodings of a single input. The outer verdict applies to the selected source function.

Read the [source-level example](structured.md) for the original argument names, returned values, failed guarantee and helper evidence. The outer `translation` fingerprint covers the scalar worker, the compiled [translator](projection/readme.md) and the [probe template](probe.apace).

One direct byte-array argument longer than 32 bytes can supply a read-only window. It starts at the first direct `u32` argument, or at zero if there is none. For example, [word](../../apps/inspect/inspect.apace) uses a 16 MiB buffer and a position `p`. Its four loop iterations read `p` through `p + 3`. The check covers every admitted position and every byte combination. It checks each read against the full array length, so the last exact fit is valid.

The window takes two scalar parameters. It supports indices from the starting position through seven bytes beyond it, using constant additions or unrolled loop indices. With no position argument, use constant indices 0 through 7. Writes and independent offsets fall outside this representation. See [large-array examples](structured.md#large-byte-arrays) for how to read the resulting counterexamples.

For a single function with `(ensure true)`, the checker can omit the prospective result. It can track a large array by length alone, checking each access and the expressions that supply the index and value. This also handles loops that build a fixed-size buffer with `next` and return it unchanged in `finish`. The checker can use one extra scalar parameter to cover every iteration, even for a variable range. An established result means the function runs safely on its admitted inputs. The contract says nothing about the contents it returns.

A full safety check can use the separate proofs of reachable helpers. It checks call arguments and requirements, then keeps the parts of each helper’s result that affect later checks. For example, the [Apple silicon emitter](../../compiler/macos/arm64.apace) uses the updated block length to check space for the next instruction. The [emission tests](tests/emission.apace) also check exact fits, branch words and rejected inputs.

If a proof needs unavailable array contents or an unsupported loop, a shorter check can still find a fault before that point or during the first iteration. A successful short check cannot establish the function. For a single `prove` request, the checker can also try [concrete inputs](structured.md#concrete-inputs) after a helper failure, a translation limit or an unfinished scalar proof. A fault on a reached path can refute the selected function. Every other outcome leaves the original uncertainty in place. See [buffer examples](tests/buffers.apace) and [how to replay a fault](structured.md#safety-checks).

For a function with `(ensure true)` whose requirement can be checked without fresh values, the checker can also try each large-array read and each scalar result from a checked helper with an independent value of the right type. A helper returning a structured value can supply arbitrary components of the declared types. Only the scalar components needed by the checks count toward the limit of eight, including fields used only in the requirement. It still checks call arguments and requirements. The [buffer tests](tests/buffers.apace) exercise this path with `byte_range` and `scan_bytes`. Repeated reads or calls can disagree in this model, so only a successful safety proof counts. Look for `"label":"independent_reads"` under `projection`. The [translation notes](projection/readme.md#independent-reads) explain the bounds this check recognizes.

For an expression guarantee, a single check can use the same independent reads to prove the guarantee on the actual answer and check that it evaluates safely on an arbitrary prospective result. Look for `"label":"result_check"`. For example, [the decimal formatter](../../apps/inspect/inspect.apace) returns a buffer and the number of digits. The proof checks that the length is between one and ten for both early returns and the end of the loop. It need not compare individual output bytes.

For longer loops this retry can check an arbitrary iteration with any incoming scalar state, a buffer with its fixed length or a pair of supported components. When a proof needs a relation between successive iterations, the checker can retry with [induction](induction/readme.md). One example is the [decimal literal reader](checker.apace). The literal reader rejects invalid token spans, empty numbers, non-digits and values outside the requested `u8` or `u32` range. The [literal tests](tests/numbers.apace) check the decoded values and the unsupported result.

The checker’s [argument lookup](checker.apace) searches up to eight slots. It checks the argument list and name indices before reading them and follows only entries that contain a name and type and end inside the list. A matching name returns its zero-based slot. A missing name or malformed link returns 9. The [lookup tests](tests/slots.apace) exercise the last slot in the token table and invalid links.

A safety proof that reaches the solver’s work limit can also split a small first parameter into [separate checks](projection/readme.md#bounded-first-input). The checker first proves that all values from 32 upward are excluded, then checks every smaller value. A result labelled `bounded_input` reports the number of values admitting at least one input. The [split test](tests/product.draft) repairs a subtraction at the upper bound and checks that all 32 cases admit inputs.

When a single check with `(require true)` reaches the solver's work limit, the adapter can retry with up to eight independent equality tests between inputs packed into one byte. All actual inputs produce one of the tested truth assignments. Some assignments may be impossible, so only a successful universal proof transfers. The adapter discards failed retries. A successful retry has `"abstract_equalities":true` in JSON. This is how the two [generic search](../../stdlib/std_sequence/sequence.apace) instances can be checked without enumerating keys.

## Check a helper inside a process

The [portable toolkit](../../readme.md#use-apace-in-another-project) includes the compiler for [process programs](../../compiler/process/readme.md). Its `apace-author scalar`, `impact` and `reconcile` commands recognize the exact process import and use that compiler to validate the entire program. This lets you check a pure helper even if the complete process exceeds the ordinary compiler’s frame limit. The standalone author uses its ordinary compiler.

Compare versions with the same target. Adding or removing the import across a comparison returns `unknown` with reason `target_mismatch`. A successful check of a scalar function does not establish any property of file operations, locks or other effects. Calls through the system import are outside the scalar profile.

## Check all scalar functions

```sh
apps/author/apace-author scalar apps/author/author.apace --all
apps/author/apace-author scalar verification/scalar/tests/calls.apace --all --json
```

`--all` compiles the whole source once. It selects every function whose arguments and result use only `bool`, `u8` and `u32`, including functions without arguments. It reports each one by stable ID. A failure in one function leaves the other results available. To see a successful check's input counts, run `scalar FILE @ID` or use the JSON report.

The summary counts established, refuted and unknown verdicts separately. Functions with structured arguments or results are counted as non-scalar and excluded. A scalar signature with too many arguments, an unsupported body or a helper the checker cannot verify stays in the report as unknown. Record declarations have no verdict.

`established_literal_true` counts established functions whose guarantee is exactly `(ensure true)`. They run without faults on admitted inputs but may return any value of the declared type. Individual reports mark these guarantees as `literal_true` and other expressions as `expression`. The latter can still be weak or tautological. Two-version reports include both `guarantee` and `guarantee_after` and check the actual answers even when either guarantee permits every result.

Success requires at least one selected function and an established verdict for every selection. Any refutation, unknown or empty selection returns status 1. A passing batch establishes only the selected contracts. It says nothing about the rest of the program or any file operations.

The JSON object includes the source and checker identifiers, `excluded`, `established`, `refuted`, `unknown` and a `definitions` array in ID order. Each entry has a target ID, label, role `scalar` and the same `result` as an individual JSON check. The [batch tests](tests/batch.draft) compare those results byte for byte.

## Compare real helpers with reference answers

Run [`.build/scalar-references`](tests/references.draft) to compare application, compiler and checker helpers against alternative definitions. The test checks that every input is still admitted. It inspects temporary drafts and leaves the original programs untouched.

- `digit` and `letter` use the bit patterns for ASCII digits, lowercase letters and underscore.
- `permission` tests whether the flags change the complement of the permission mask.
- `fits` computes the end offset after ruling out overflow. The inspector uses a subtraction instead.
- `aligned` lists zero and all 32 powers of two that fit in a word. For each permitted alignment, it checks whether the address and file offset have the same low bits.

Each of the last two comparisons covers 2⁹⁶ inputs. In a trial that removed the power-of-two test from `aligned`, the checker found 7,958,624,216,458,257,760,256,000 changed answers. One example is an alignment of `0xc0000000` with an address and offset of zero.

### Check the same helper across compiler targets

The Linux and Apple silicon compilers use the same ID for `child_role`. The [Linux source](../../compiler/b.apace) and the [original planner](../../bootstrap/planner.apace) admit arbitrary input words for this private helper. At `(14, 0, 4294967295, 0)`, computing the next position overflows. The Apple silicon version checks the upper bound first.

An actual child has a zero-based position below its parent's child count. The reference test makes temporary copies with that condition, checks the older planner separately and compares both B implementations on all 604,462,909,666,577,098,997,760 such inputs. Their answers agree. This check assumes the caller supplies a valid position. It leaves the frozen seed and Linux reproduction inputs unchanged.

The [Linux development compiler](../../compiler/linux/readme.md#test-the-helper) applies the same guard as the Apple silicon compiler. Its regression test compares the two helpers on all 2⁸⁰ inputs, including out-of-range positions, and runs the original overflow case against both Linux versions.

### Follow calls through the compiler

```sh
work=$(mktemp -d)
.build/macos assemble --draft > "$work/mac.apace"
apps/author/apace-author scalar "$work/mac.apace" address_words
```

The Apple silicon compiler's `address_words` calls `immediate_words` directly and through `slot_words`. The checker validates both helpers, then checks the outer function over all 8,589,934,592 combinations of offset and addressing mode. The reference test also verifies that a single formula without calls gives the same answers.

Each call uses its enclosing function's local `use` binding. All arguments must evaluate successfully, even when the callee ignores a parameter. A skipped call evaluates no arguments. If the caller passes a value outside a valid helper's domain, `body_fault` gives the caller's inputs.

Establishing a function requires a separate proof of every referenced helper on its **own** domain, including helpers called only in skipped branches. A failed or unsupported helper leaves the selected function `unknown` with reason `helper` unless a single structured check independently refutes the caller. The JSON report names the affected side and includes the helper's own result and any counterexample. An unused `use` declaration adds no behavioral obligation.

For scalar comparisons, Apace proves each version's helpers before comparing the selected function. The [request writer](request.draft) omits the already proved guarantee from repeated helper expansions by substituting `true` in the worker's private input. Both versions keep the original helper requirements and bodies. Both selected guarantees are checked in full, including their sets of allowed results. The [single](driver.draft) and [batch](groups.draft) drivers apply this rule only after the helper checks succeed.

### Check a loop

```sh
apps/author/apace-author scalar verification/scalar/tests/loops.apace prefix
apps/author/apace-author scalar verification/scalar/checker.apace input_bits
```

The [prefix counter](tests/loops.apace) checks eight bits in a byte. It stops before the specified cutoff and counts the set bits it visits. Its contract bounds the result at eight. The [tests](tests/run.draft) also compare the compiled program with a division-and-remainder implementation for all 65,536 input pairs. When a draft counts the cutoff bit as well, the native comparison and the scalar checker both find 1,024 changed answers.

The checker’s own `input_bits` adds up the widths of eight argument slots. Each iteration calls `bit_width`, which calls `kind_width`. The [reference check](tests/references.draft) extracts all eight two-bit fields directly and compares the sums over all 4,294,967,296 signatures.

## Compare two versions

Try changing the inspector's test for whether a range fits. The draft disallows a range starting at the end of the file, even when the range is empty.

```sh
out=$(mktemp -d)
"$a" focus "$inspect" fits > "$out/focus"
cat "$out/focus"
read -r _ base < "$out/focus"
"$a" change "$inspect" > "$out/draft.apace" <<CHANGE
(change $base
  (set fits
    (body (and (gt used offset) (le size (sub used offset))))))
CHANGE
"$a" scalar "$inspect" fits "$out/draft.apace"
```

```text
fits · 79,228,162,514,264,337,593,543,950,336 inputs checked
Draft  The guarantee rejects the returned value false at (0, 0, 0).
```

There is one violation for each possible file length. The JSON report counts 4,294,967,296 failing inputs. The comparison returns 1. Selecting `@f2598645df89594f8c859467e670d2cf` instead of `fits` gives the same result. The selection resolves against the original program once. Renaming a function in the draft preserves its ID.

Use `-` for one program on stdin. Add `--json` at the end for a machine-readable report. Counts are decimal integers and can exceed 64 bits. Use an integer-preserving reader.

| Status | Exit | Meaning |
|---|---:|---|
| `established` | 0 | The selected function is valid and any requested comparison established exact preservation. |
| `refuted` | 1 | A required property failed. The report gives an example unless the function admits no input. |
| `unknown` | 1 | An input, operation or resource limit prevented a verdict. |

Usage and missing builds return 2. Host I/O failures may stop the command without a report. Treat only a successful command with an established verdict as a completed check.

## What the report covers

The checker follows the [function validation rules](../../docs/verification.md#deriving-the-required-claims). It checks that the requirement is defined on every typed input and admits at least one. For each admitted input, the guarantee must be defined on **every typed result**, including results the body never returns. The body must be defined and satisfy the guarantee. Fault checks respect the selected branch and short-circuit evaluation. Even an unused `let` initializer must succeed when executed.

For the counting checker, the JSON field `checked` counts every typed input. A valid function reports `admitted`. If validation fails, the diagnostic distinguishes requirement faults, empty domains, guarantee faults, body faults and returned values that violate the guarantee. A failed function gets no comparison counts.

For two valid functions, `admitted_after` counts the draft's domain. The other counts follow [exact preservation](../../docs/changes.md#what-preservation-means).

| Field | Count |
|---|---|
| `lost`, `gained` | Inputs admitted only by the original or only by the draft |
| `returned` | Shared inputs with different answers |
| `added_pairs`, `removed_pairs` | Individual input and result combinations newly permitted or newly forbidden on shared inputs |

The findings may overlap. The report gives one witness for the first difference in table order. `failing_inputs` or `failing_pairs` counts that finding. The example uses positional inputs and includes the relevant answers or prospective result. A witness need not be the smallest tuple.

Both programs must compile. The comparison protects the selected function's behavior. The two programs can use different helpers and give them different contracts. No claim is made about unrelated functions, callers, task permissions or native code generation. Source and checker fingerprints help identify a run. Recheck from those sources and the same tool to reproduce the decision.

## Follow a change through its callers

`apace-author impact FILE DRAFT` compares the edited definitions and their direct and transitive dependents. Both complete programs must compile. The tool pairs definitions by stable ID, even when a label has changed. It finds dependents in the draft, ignoring unused aliases and including references to changed record types. The comparison resolves calls using each version's own bindings.

For example, widen a mask from four bits to five in the [small test program](tests/impact.apace).

```sh
a=apps/author/apace-author
src=verification/scalar/tests/impact.apace
out=$(mktemp -d)
"$a" focus "$src" low_bits > "$out/focus"
cat "$out/focus"
read -r _ base < "$out/focus"
"$a" change "$src" > "$out/wide" <<EOF
(change $base (set low_bits (body (band n 31))))
EOF
"$a" impact "$src" "$out/wide"
```

The wider mask changes 128 answers in `low_bits`, eight in `selected` and eight in its caller `enabled`. For input `(16, true)`, `enabled` now returns true. The checker proves that `odd` still gives the same answers for all 256 inputs. It reads only the lowest bit.

A difference or an incomplete comparison returns status 1. Each affected function gets its own verdict, so an unsupported caller leaves the other results available. Structured signatures use [`prove`](#check-structured-values). Scalar signatures use `scalar`. New and removed IDs, changed exports, record edits and functions outside the selected profile give `unknown`. Two identical canonical programs need no comparisons. A successful report makes no claim about unchanged, unrelated definitions, process effects or authorization to accept the change.

Add `--json` to get the two snapshot handles, checker fingerprint, counts by verdict and a stable ID-ordered `definitions` array. Each entry has a role (`edited` or `dependent`) and a `result` with the ordinary comparison or an explanation of missing coverage. The [call graph](graph.draft) identifies affected definitions in the compiler-checked streams.

## Preserve unchanged callers

Use `impact --preserve FILE DRAFT` or `reconcile --preserve BASE HEAD DRAFT` for a pure refactor when callers are too large to check directly. Each existing function with a semantic edit must pass a direct comparison. Pure callers that see the same admission and answers at every changed call keep their existing behavior, including any existing faults. Use the default check to establish the callers' own contracts as well.

The report lists direct checks first, followed by inferred results, each group in ID order. `preserved` includes unchanged callers and label-only edits. The `basis` field distinguishes `calls` from `label`. A rename must leave every other canonical part unchanged, including local bindings. Reusing a label is safe because calls identify their targets by ID. Any failed or incomplete edit leaves inferred verdicts unknown. The complete reserved system import excludes process programs from this mode. An ordinary definition with the same ID remains eligible.

An extracted helper must be private, have a fresh ID and be called from the draft. The report gives it the role `extracted` and checks its contract over its own domain. The old caller still has to agree on every input. A new unused function, a removed definition, a changed export or an ID collision at the new head blocks reconciliation. An [issued task](../../apps/author/readme.md#assign-a-refactor-in-the-inspector) grants writes to existing parts only.

An issued stream task with `(preserve exports)` first tries this same check. If that proof fails or is incomplete, it follows semantic edits through the draft’s callers. It validates each affected private function against its own draft contract and compares each affected export against the original. A failed or incomplete check here blocks the proposal. The same rule applies against the new head during `rebase`.

When the task takes this second path, the totals and `definitions` in `diff --task --json` describe the direct checks. A `private` row checks the draft alone. An `export` row compares both programs. The separate `local_comparisons` array keeps the first attempt’s evidence, including any changed private answers. The standalone `impact --preserve` and `reconcile --preserve` commands still require local equivalence.

Run [the inspector test](tests/application.draft) with `.build/scalar-application` from the repository root. It reverses the order of the bounds checks in `fits`, merges that change with a concurrent rename, checks all six callers for preservation, then builds and runs the result on ELF and APX files. A second proposal changes both the contract and body to reject exact end offsets. That proposal produces no merged source.

## Reconcile a refactor with a newer program

Two people can start from the same file. One renames a helper and the other rewrites its body. Use `apace-author reconcile BASE HEAD DRAFT` to try the rewrite on the renamed version.

```sh
set -eu
a=apps/author/apace-author
src=verification/scalar/tests/impact.apace
out=$(mktemp -d)
"$a" focus "$src" low_bits > "$out/focus"
cat "$out/focus"
read -r _ base < "$out/focus"
echo "(change $base (set low_bits (label nibble)))" | "$a" change "$src" > "$out/head"
echo "(change $base (set low_bits (body (rem n 16))))" | "$a" change "$src" > "$out/draft"
"$a" reconcile "$src" "$out/head" "$out/draft" > "$out/combined"
"$a" focus "$out/combined" nibble
```

The result keeps the original ID, the name `nibble` and the remainder operation. The checker establishes preservation for the helper and three callers twice. First it compares the proposed draft to its base. Then it compares the combined program to the current head, including new callers.

The merge always runs. If both canonical inputs of the second comparison match the first pair byte for byte, `reconcile` reuses that successful result within this invocation. A change to either program requires a fresh check. Comparing a file to an identical copy also requires just one compilation. The checker still examines the selected functions and reports any faults.

The [author](../../apps/author/author.apace) matches IDs and treats a label, contract and body as separate parts. Identical edits agree. Different edits to the same part conflict. The default mode can replace existing parts only. Other edits at the head survive. Use `impact` separately to review the head itself.

Even independent edits can disagree about behavior. Suppose a draft replaces `selected`'s call to `low_bits` with its original mask of 15, while the current version widens the helper's mask to 31. Both edits fit together structurally. The [second check](tests/reconcile.draft) finds eight changed answers in `selected` and eight in `enabled`. The command reports an example and emits no program.

A conflict, failed compilation, changed behavior or unknown verdict stops the operation. All three canonical programs together must fit one author request. Success prints a canonical draft and leaves every file untouched. No permission or approval follows from it. Use `rebase` for an issued [pure stream](../../apps/author/readme.md#assign-a-refactor-in-the-inspector) or [planner](../../apps/author/readme.md#recheck-concurrent-edits) task.

## Check a compiler helper with six arguments

The Apple silicon optimizer uses `last_use` to decide whether an instruction reads a particular slot. The [reference check](tests/references.draft) groups the operation numbers by which operands they read. Apace checks the two implementations over every combination of an operation byte and five 32-bit words, or 2¹⁶⁸ inputs. To check the helper’s own contract, run the following from the repository root.

```sh
.build/macos assemble --draft | apps/author/apace-author scalar - last_use
```

Counts in JSON are decimal integers. Read them with a parser that preserves large integers if you need exact totals.

## Supported source

The selected function and each helper can take zero to eight `bool`, `u8` or `u32` arguments totaling at most 256 bits and return one scalar result. Both versions of the selected function must have identical argument types in order and the same result type. The argument names may change.

- Literals, variables, `result`, `let`, `if`, `and`, `or`, `not`, `eq`, `le`, `gt`.
- Checked `add`, `sub`, `mul`, `div`, `rem`, `convert` and exact scalar `as`. Overflow, underflow, division by zero and remainder by zero are faults on executed paths.
- `band`, `bor`, `bxor`, `bnot`, `shl`, `shr`. The full shift count must be less than the width of the shifted value.

Bodies may call other functions in this profile and use nested loops with scalar states. The range must be a literal such as `8`, `(u8 8)` or `(u32 8)`. The item has the literal’s type. A step can use `if` and `let` before `next` or `stop`. The initial state is evaluated even for an empty range. A stop returns its value immediately and skips the remaining iterations and `finish`. The result type can differ from the state type.

Compiler C forbids cycles and excludes calls and loops from contracts. The counting checker requires literal bounds and scalar values even in a skipped branch. [Single-source checks](#check-larger-functions) can also use induction. The rest of the program can use the [Compiler C profile](../../compiler/c/readme.md).

Try `apps/author/apace-author scalar compiler/conformance/packets.apace marker`. The packet marker tests divisibility and takes a quotient. When the second byte is zero, the first condition skips both operations. The check covers all 65,536 byte pairs.

The same arithmetic works on 32-bit words within the diagram limit. For example, the checker establishes that `(add (mul (div x (u32 10)) (u32 10)) (rem x (u32 10)))` equals `x` for every `u32`. Two unrestricted 32-bit factors exhaust the current limit and give `unknown`.

## How the checker works

The [Apace driver](driver.draft) validates each complete canonical program. It reads distinct inputs in parallel while computing the snapshots and checker identity. When the inputs look canonical it can start the stream compiler early, once per distinct input. It uses those results only if the reader succeeds, the target is a pure stream and each input matches the reader’s output byte for byte. Otherwise it compiles the canonical output with the selected compiler. For `impact`, the driver can plan affected calls from the canonical programs while compilation finishes. It uses the plan only after both programs pass validation. A process program uses the matching process compiler when available. A change between stream and process targets is rejected, and caller preservation needs a pure stream program.

The [installer](../../apps/install.draft) publishes read-only executables by atomic replacement. The driver [pins](pin.draft) the reader, compiler and checker in a private directory for each invocation. The projection and induction workers use the same rules. It can hard-link owner-only, read-only executables on the same filesystem. It copies writable tools and files it cannot link. Rebuild tools through the installer so a replacement leaves any running check on its original files. Changing permissions and writing to an installed executable in place could also change a linked copy during a check.

The driver [collects calls](graph.draft) independently for each snapshot and validates helpers in dependency order. The private [Apace worker](checker.apace) assumes that validation and reads the [keyword row](request.draft) shared by individual and batch checks. It resolves each call again from the source. Its trust assumptions include the reader, compiler, adapter, decision procedure and [report renderer](report.draft).

Within one `scalar --all` or `impact` invocation, the [batch driver](batch.draft) collects calls by ID for each snapshot. Callers on the same side share a helper’s full-domain check. The base and draft have separate indexes. A successful check can serve both versions only when the complete canonical definition and every transitive dependency match byte for byte in the same resolved order. A matching ID alone is insufficient. Failures are checked separately on each side and reported with the witness and the current caller’s ID. All temporary evidence expires with the command.

The [request planner](groups.draft) can also send up to 64 independent checks to the same worker. It checks helpers in dependency order, starting with those that make no calls. Each caller waits for every helper it needs on both sides. If several helpers fail, the report uses the first failure in the same order as an individual check, starting with the base. Each request keeps its own keyword row, tokens, expressions, diagram and solver budget. An ASCII record separator divides requests within the 65,536-byte input. The worker returns one 452-byte reply per request in order. The adapter checks the byte count, associates each result with its original ID and checks that ID again when assembling the report. The planner records whether each selected guarantee is literal `true` alongside the ID, so the renderer can label both versions without rereading the programs. If the worker stops early or the reply count differs, the adapter repeats the checks individually.

### Measuring batch checks

On Apple silicon, `scalar FILE --all --json` on the [Accord process](https://github.com/awhirling/accord/tree/aed4e8d) took 5.35 seconds before this change and 1.65 seconds after. The worker ran 28 times, down from 78. For `impact FILE DRAFT --json` after renaming the `ac_size` label, the times were 7.49 and 1.21 seconds. These are medians of five alternating runs per version on the same 624,315-byte source. Both JSON reports matched their earlier versions byte for byte, including all unknowns.

On Apple silicon, `scalar --all` with JSON output for a 654,974-byte Accord program took a median of 1.28 seconds, down from 1.70 seconds with individual workers. The Mac compiler source went from 2.40 to 1.56 seconds. Each pair used five alternating runs after warm-up. A generated program with 1,022 independent functions applying byte masks went from 24.6 to 1.04 seconds. Swapping the operands of each mask and running `impact` went from 50.6 to 2.11 seconds. These last two figures use three alternating runs after warm-up while other tests were active. The largest gains are for many small functions. Every report matched apart from the checker fingerprint.

In a separate comparison of the adapter with and without batching for callers, 127 functions called the same byte mask. On Apple silicon, median time for `scalar --all --json` fell from 3.49 to 0.30 seconds. For `impact` after swapping the operands of the mask, it fell from 5.32 to 0.39 seconds. Replacing the mask with `(add n 1)` refuted the helper for input 255 and left all 127 callers unknown. That comparison fell from 2.36 to 0.34 seconds. These are five alternating runs after warm-up with other tests active. All reports matched byte for byte.

To reproduce the shared-helper workload, run these commands from the checkout. Use a count from 2 through 1,022. The last comparison returns status 1 and includes the failing input.

```sh
work=$(mktemp -d)
for variant in mask equivalent fault; do
    .build/scalar-callers 128 "$variant" > "$work/$variant"
done
a=apps/author/apace-author
time "$a" scalar "$work/mask" --all --json > "$work/all.json"
time "$a" impact "$work/mask" "$work/equivalent" --json > "$work/same.json"
time "$a" impact "$work/mask" "$work/fault" --json > "$work/fault.json"
```

### From expressions to verdicts

1. `scan`, `definition` and `expressions` index the selected source and visit operands before their operators. The guarantee is interpreted twice, with a free result and with the actual answer.
2. `claims` adds the predicates to test. `operation_at` produces a Boolean circuit for each expression. Each word has value bits and a separate fault flag. A conditional propagates only the selected arm's fault. Addition and subtraction propagate carry and borrow one bit at a time.
3. `solve` computes a reduced ordered binary decision diagram for each circuit output. Input and result bits are interleaved from least significant to most significant. A node tests one bit. Equal children collapse. Identical rank and child triples share a node. The cache checks all three operands on every hit.
4. `describe` marks the diagram roots used for counts and failures. `populations` follows their children in reverse construction order, then counts satisfying assignments from children upward for just those nodes, accounting for every skipped rank. The worker allocates one variable for each bit of the arguments and prospective result. When a question counts inputs alone, `cardinality` divides out the result dimensions. Eleven base-100,000,000 digits hold counts through 2²⁸⁸ exactly. If a digit is invalid or the count exceeds that storage, the worker propagates an invalid count and reports a work limit. `witness` follows a satisfying path and assigns zero to skipped bits.

When checking a single definition with `(ensure true)`, only faults can disqualify the body. For example, `(eq (shl x 16) y)` cannot fault for two `u32` inputs. The checker can establish this across all 2⁶⁴ inputs without building the diagram for the comparison. Asking whether the comparison is always true or whether two versions give the same answer still requires that diagram and currently reaches the work limit.

The optimization runs after parsing, helper checks and loop expansion. `safe_values` marks expressions whose own fault flag is always clear. A variable reference reads a value already bound by its enclosing expression. Any fault in that binding still belongs to the enclosing expression. `fault_check` walks backward from the requirement and both readings of the guarantee. It substitutes a same-width zero only where the fault flag is clear and no later check needs the value. `mark_inputs` preserves the conditions that select reachable faults and the operands of checked operations. The solver still checks unused strict bindings. Comparisons of two programs always keep both answers.

When a quotient or remainder goes unused, internal operation 41 checks for a zero divisor and keeps both operands' fault flags. It scans the divisor once. For a discarded product with an adjacent unshared right literal, the checker can test overflow by subtracting the other operand from `floor(max / literal)`. For a zero literal the threshold is `max`. Live arithmetic results retain the full operation.

Each snapshot can contribute up to 32 distinct functions, including the selected one. The worker accepts 65,536 request bytes including the keyword row, up to 2,039 indexed tokens and 998 expression slots shared across both sides and both readings of their guarantees. Each call site expands the callee with its own argument bindings. Comparisons reuse separate proofs of helper guarantees. Each unrolled iteration also consumes slots. A small helper can exceed the expression budget when called repeatedly, including in a loop. Exhausting this budget gives `unknown` with reason `expression`.

The worker has 65,536 diagram slots including constants and variables, a 64-entry collision search bound and four million solver steps. A limit yields `unknown`. Some short expressions can exhaust the diagram even when all inputs have a simple answer.

### Reading the implementation

Use `apps/author/apace-author focus verification/scalar/checker.apace solve` to inspect the diagram builder. The following indices are private to this worker.

- `keyword` uses positions 2 through 26 directly and maps 27–29 to expression codes 32–34 for `mul`, `div` and `rem`. Codes 27–31 mean input, constant, alias, fault flag and conjunction with a negated second operand.
- For calls the adapter adds keyword 30, which maps to code 35. `expressions` visits each argument once, then walks the helper's requirement, body and guarantee using the actual result. It folds argument faults into the guarantee's fault flag with the same strict rule as `let`. `callee_fault` also rejects a false requirement or guarantee.
- When a group contains a loop, the keyword row includes `call` followed by `loop`, `range`, `next`, `stop` and `finish` at positions 31–35. These last five map to codes 36–40 during traversal. The solver sees only the existing scalar operations.
- `goal` uses rows 0–6 for original validity and 7–13 for draft validity. Rows 14–16 test lost, gained and common inputs. Rows 17–18 compare answers. Rows 19–22 compare allowed results. `test_row` selects the predicates used for counts and witnesses.
- Each of the 1,024 expression slots reserves 256 wire addresses. Offsets 0–219 hold temporary values, 220–223 compute the fault flag and 224–255 hold result bits. Addresses 0 and 1 are constants. Up to 288 input and prospective result bits occupy consecutive addresses starting at 2. The first expression starts at address 512. The high bits of the program counter select the expression. The low 13 bits select an operation in its circuit.
- `operation_at` checks the slot, operand indices, widths and position in the circuit before dispatch. A shift of an 8-bit or 32-bit word uses three or five stages. Each stage needs one temporary wire per bit. The remaining bits of the shift count need at most 29 or 27 more wires, for totals of 53 or 187. If the operation is out of bounds, `solve` stops and the check returns `unknown`. The [gate tests](tests/gates.apace) exercise the last valid operands, invalid schedules and arithmetic bounds.
- `solve` evaluates each gate as a choice between two diagrams under a third. Job phases 0, 1 and 2 start a choice, resume after its low branch and combine both branches. The node table starts with the same constants and variables as the wire table.

### How loops expand

The walker revisits the same source tokens with a new state and a constant item at each iteration. `loop_start` reserves the two slots of the state clause for the cumulative stop flag and current state. The item clause holds the index expression, accumulated answer and literal bound. The first pass checks even a zero-trip step for unsupported syntax, then discards its values and faults for an empty range.

`step_result` records up to three expression IDs in the first three token slots of a completed step. They represent the possible next state, whether to stop and the possible stop answer. Zero marks an absent value. The stop flag is always present, distinguishing a step from an ordinary expression. `step_arm` merges the values from the two arms of an `if` when both arms can supply them.

`advance_loop` uses a strict `let` to carry state faults into the stop test, even when a step ignores its state. A short-circuit `or` preserves an earlier stop and skips later tests. The first selected stop answer wins. `loop_value` checks the last assignment before evaluating `finish` and masks both when a stop was selected.

### Arithmetic

`arithmetic_row` consumes one bit per round, most significant first. Two 32-bit buffers alternate, leaving the previous round's bits available until the new word is complete. Each round uses six operations per bit plus two for bookkeeping.

- Multiplication doubles the partial product and conditionally adds the multiplicand. A bit shifted out of the word or a carry out of the addition sets the overflow flag for all later rounds. For a literal right operand, the checker skips rounds for leading zero bits. Both buffers and the carry start at zero, so those rounds leave them unchanged. Both operands still contribute their fault flags, even for multiplication by zero.
- Division shifts in one dividend bit and subtracts the divisor. A borrow keeps the shifted remainder and sets the quotient bit to zero. Otherwise the difference becomes the new remainder and the bit is one. The shifted value fits because it cannot exceed the dividend prefix consumed so far. Both division and remainder check whether any divisor bit was set.

Run `.build/scalar-run` after building. The suite checks exact counts up to 87 decimal digits, reached and skipped faults, capacity failures and a comparison against a [native loop](tests/cases.apace). The [arithmetic oracle](tests/arithmetic.apace) uses repeated addition and subtraction to check each product, quotient, remainder and fault on all 65,536 byte pairs.
