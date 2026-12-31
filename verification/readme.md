# Apace reference evaluator and checker

For compiler B programs, [verify an individual scalar function](scalar/readme.md). For the planner, you can [adopt a reviewed comparison](adoption/readme.md) or [compare every native answer with the evaluator](translation/readme.md).

First native implementation of the [write planner exercise](../docs/bootstrap-stages.md#first-agent-edit). Both programs read Apace source. The [evaluator](evaluate.apace) runs one call. The [checker](check.apace) covers the whole input domain and can compare two public functions under [exact preservation](../docs/changes.md#what-preservation-means) with optional [intentional changes](#intentional-changes).

These are development tools with a small input profile. They share a [reader and expression evaluator](core.apace) written in Apace B. Neither consumes the compiler's internal operations, emitted instructions or a verdict from the other program. A defect in the shared code or bootstrap compiler can affect both. The checker does not authorize an edit, qualify a native image or remove runtime checks.

## Build and run

Run from the repository root. Use a [native Mac compiler](../compiler/macos/readme.md#rebuild-from-linux-b2) or a [Linux x86-64 B2 compiler](../compiler/readme.md#rebuild-from-source) on its corresponding host. Combine the common source and one suffix in that order. The suffixes continue the same canonical stream.

On Apple silicon, with `work` set to the Mac compiler directory, run the following.

```sh
set -eu
umask 077
out=$(mktemp -d /tmp/apace-verify.XXXXXXXX)
for tool in evaluate check tests/oracle; do
    name=${tool##*/}
    cat verification/core.apace "verification/$tool.apace" > "$out/$name.apace"
    "$work/mac0" < "$out/$name.apace" > "$out/$name.o"
    xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$out/$name.o" -o "$out/$name"
    codesign --verify --strict "$out/$name"
done
```

On Linux x86-64 use the same loop with `b` set by the B2 rebuild. Replace the three lines starting at the compiler invocation with these two.

```sh
    "$b/b2" < "$out/$name.apace" > "$out/$name"
    chmod 700 "$out/$name"
```

Try the [original](fixtures/base.apace), [A](fixtures/a.apace), [B](fixtures/b.apace) and [both edits](fixtures/ab.apace).

```sh
plans=verification/fixtures
{ printf '6 3 3\n'; cat "$plans/base.apace"; } | "$out/evaluate"
{ printf '6 3 4\n'; cat "$plans/ab.apace"; } | "$out/evaluate"
"$out/check" < "$plans/base.apace"
cat "$plans/base.apace" "$plans/a.apace" | "$out/check"
cat "$plans/base.apace" "$plans/b.apace" | "$out/check"
"$out/check" < "$plans/ab.apace"
sh verification/tests/run.sh "$out"
```

Expected responses in order, before the test suite.

```text
some 6
fault call_require 6 3 4 482 316
established 8421376 8421376
established exact 8421376 8421376
established exact 8421376 2829056
refuted call_require 0 0 1 476 310 5592320
```

Both edits together remove the caller's guard and require the callee to receive only writes that fit. For `6 3 4` the callee requires four bytes of room and only three remain. The evaluator stops before entering the helper body. The checker finds the first failing triple in numeric order, `0 0 1`, and counts 5,592,320 failing triples.

## Intentional changes

Use [`apace-author verify`](../apps/author/readme.md#verify-a-bug-fix) to check a proposal under a pinned task version. For independent replay, put the resolved cases inside `(intent ...)` before the source. One snapshot checks that the requested cases make sense against the base. Adding a second snapshot checks the proposed fix. The raw checker takes the header as supplied and knows nothing about write permissions or who issued the task.

```sh
bug=verification/tests/changed.apace
caller=@027378efb0544b6e8ab934f4ae56f098
cat > "$out/intent" <<EOF
(intent
  (replace $caller (when (eq (sum sent count) size)) (expect (some size)))
  (extend $caller (when (gt sent size)) (expect none)))
EOF
cat "$out/intent" "$bug" | "$out/check"
cat "$out/intent" "$bug" verification/fixtures/extended.apace | "$out/check"
```

```text
established intent 32896 8355840 8388736
established repair 32896 8355840 8388736
```

The counts give the inputs selected by `replace`, the inputs selected by `extend` and the inputs where admission, permitted results or actual answers change. Each input counts at most once in the last number. A replacement can include already-correct answers if at least one promise or answer changes in that case.

The checker resolves each case as a guard and an option expression over the base export's three arguments. It uses their positions even if the candidate renames them. Only the export ID is eligible. Use the [predicate expressions](#accepted-source) without calls or `result`. This profile supports `expect` with one required answer. General `expect_where` predicates are outside it.

Every guard must be defined on all 16,777,216 triples. Only a selected input evaluates the expected value. A `replace` must select admitted inputs and an `extend` must select excluded inputs. On either selection the candidate must admit the input, guarantee exactly the expected answer and return it. Everywhere else the domain, permitted results and actual answers must match. Both snapshots still undergo the private function checks.

Each step intersects the old and new execution intervals with every guard, the selected outcome and the intervals over which answer equality stays constant. A separate bit per case records selection and a witnessed change. Exhausting the visit budget cannot establish a repair. The header and snapshots share the ordinary request limits, with up to 31 cases. These checks always start fresh. Incremental sessions use exact preservation only.

## Behavioral diffs

Use [`apace-author diff`](../apps/author/readme.md#see-what-changed) to compare two complete snapshots of a planner. It asks the checker for a fresh [behavioral diff](../docs/changes.md#verified-behavioral-diffs) under exact public preservation. It does not update a session or approve the change.

```sh
a=apps/author/apace-author
"$a" diff verification/tests/changed.apace verification/fixtures/a.apace --json
```

The report names the public ID and export, using the original argument names for both versions. The checker resolves each program separately and checks the private functions before sweeping the two exports. A changed public ID or export name gets an interface diagnostic with both identities. A failed call, invalid program, unsupported guarantee or empty domain prevents a complete diff. A fault never becomes a changed answer.

| Finding | Counted inputs |
|---|---|
| `gained`, `lost` | Accepted only by the draft or only by the original. The admitting side supplies the answer and guarantee. |
| `added`, `removed` | Accepted by both, with at least one newly allowed or newly forbidden result. `pairs` counts the individual input and result combinations. |
| `returned` | Accepted by both, with different actual answers. |

`changed` counts the union of these inputs. The repair above changes 32,896 inputs. Each loses permission to return `none`, gains permission to return `some(size)` and changes its actual answer. An equality guarantee allows exactly the returned value once the checker establishes it. Replacing equality with `true` adds the other 256 options per shared input, even if the answer stays the same. The permission example includes a `result` that witnesses the change.

The checker counts whole intervals on which admission and answer equality are constant. For base arguments `x, y, z`, the four disjoint regions are `y + z < x`, `y + z = x`, `y <= x and y + z > x`, and `y > x`. Sums are exact. A region contributes to `when` only if all of it belongs to the finding. If any region contains both matches and nonmatches, `when` is null. Result formulas must hold throughout every matching interval, including the slope when the interval has more than one input. Missing formulas leave the count and the first concrete example available.

`complete` means the sweep covered all 16,777,216 triples. Counts are exact, including zero. If the sweep stops at a work limit, `checked` counts a prefix in lexicographic order and `remaining` counts the unchecked suffix. Each witnessed finding is `partial` with lower bounds. Unwitnessed findings are `unknown`. An early diagnostic supplies no findings. `affected_callers` lists direct and transitive callers of edited bodies or contracts in either graph. A caller can appear even when the export behaves identically.

To replay, keep the exact source bytes, checker and command. For `--task`, keep the issued record and proposal too. The version 1 report ID covers both snapshots, the checker executable, the optional task version and decision, and the native comparison rows. Recompute the report from those inputs. The ID alone supplies no proof. A task can fail even when the diff is complete. The command returns nonzero for either an incomplete comparison or an unsuccessful task.

### Native comparison

Send byte 1, the base program, a zero byte and the draft to `check`. Together the sources fit 32,767 bytes and 958 indexed nodes. Offsets start at the first byte of the base and include the separator. For example, run the following after building `check`.

```sh
{ printf '\001'; cat verification/tests/changed.apace; printf '\000'; cat verification/fixtures/a.apace; } | "$out/check"
```

The first row starts with `diff` followed by the checked, original, draft, common and distinct changed input counts and both guarantee kinds (1 for a singleton, 2 for any option). The `export` row gives offsets of the public ID, export and three input names. Each of the five findings gives the input count, region mask, first input index, original and draft answers, both formula masks, permission witness and pair count per input. The index is `65536*x + 256*y + z`. Values 0–255 encode `some`, 256 means `none` and 257 means absent or outside the domain. Ignore example fields for empty findings.

Region bits 1, 2, 4 and 8 follow the order above. Formula bits 1, 2, 4, 8 and 16 denote `none`, `some(x)`, `some(y)`, `some(z)` and `some(y + z)`. A zero mask makes no claim. Each `caller` row gives the side (0 for original or 1 for draft) and the ID and label offsets. Require the final `end` row. Interface changes instead give one `interface` row with both ID and export offset pairs. Other failures use the ordinary [diagnostics](#request-and-response). See the [comparison tests](tests/diff.sh) for exact responses.

## Incremental verification

Start a [session](session.sh) with the directory containing `check`. Supply paths as arguments, or omit them and send one path per line on stdin. Each path names one complete snapshot. The session reads the file once and replies before reading the next path.

```sh
sh verification/session.sh "$out" "$plans/base.apace" "$plans/a.apace" "$plans/ab.apace" "$plans/a.apace"
```

The first successful validation sets the head. Each later success establishes exact preservation against the current head and replaces it. A refutation, invalid request or unfinished check leaves the head intact. In this example the last request still compares against A. Stdout contains the same decisions as separate invocations of `check`.

```text
established 8421376 8421376
established exact 8421376 8421376
refuted call_require 0 0 1 1120 954 5592320
established exact 8421376 8421376
```

Stderr identifies the request and the prior head by their position in the session. For example, `request=3 head=2 public=check-helper-dependency helper=check-contract` means the helper's new requirement triggered checks of both the helper and its caller. Replay this comparison with `cat "$plans/a.apace" "$plans/ab.apace" | "$out/check"`. Offsets exclude session framing.

### Inspect the graph

Use `--graph` to see the index after each accepted edit. In the [shared helper example](fixtures/shared.apace), both `plan_write` and the private `probe` call `advance`. Only `plan_write` checks that a write fits. Tightening the helper's requirement can therefore break a private caller even when the export still works.

```sh
{ cat "$plans/b.apace"; tail -n 2 "$plans/shared.apace"; } > "$out/tight.apace"
sh verification/session.sh "$out" --graph "$plans/shared.apace" "$out/tight.apace"
```

The first request establishes `8421376 33619968`. The second returns `refuted call_require 0 0 1 1608 1951 5592320`. The failing call at byte 1951 belongs to `probe`. The first graph remains the head.

Each graph row on stderr identifies one function by ID. `at`, `contract` and `body` are zero-based byte offsets **within the accepted file**. `binds` lists all declared targets, even for unused bindings. `callers` lists functions whose bodies contain a call to this function, including calls in branches that might never run. Both fields give distinct IDs in declaration order, separated by commas. A dash means the set is empty. `reused` reports which parts kept their expression types. `check` reports the implementation check separately. `admitted` gives that function's input count.

In the [diamond example](fixtures/diamond.apace), `plan_write` calls `probe` and then, if the write fits, `commit`. Both call `advance`. Run the following to inspect all four functions and see which checks the second request reuses.

```sh
sh verification/session.sh "$out" --graph "$plans/diamond.apace" "$plans/diamond.apace"
```

### What can be reused

The checker restores the previous tokens and declarations, scans the candidate and matches definitions by stable ID. It checks the complete candidate's IDs, export and bindings, including deleted targets. It compares the contract and body trees independently, ignoring whitespace, declaration order and labels. A body also depends on its ordered input names. The checker relocates retained operations and types to the current token positions and resolves changed expressions from their children.

The index stores a set of incoming callers for each function. An unchanged body carries its call membership to the new slots for both IDs. A new or changed body supplies fresh edges. Deleting a caller removes its edges. The checker resolves each call site against the current bindings, even when it reuses the expression's type.

After resolving the candidate, the checker compares the operations in each changed requirement, guarantee and body with the same function in the head. It checks tree structure, operation, type, argument position, literal value and the target ID of each call. Renaming a parameter can produce `reused=none check=reuse`. The checker recomputed the types and found the same operations. Swapping two call targets changes those operations even if the set of callees stays the same. Changes in the callees still propagate through the updated graph.

The checker plans work from callees to callers. It follows every affected path until it reaches a checked function whose unchanged contract fixes the answer. In the diamond, changing the answer of `advance` under `ensure true` would require checking both `probe` and `commit`, then `plan_write`. With the example's actual contract, an equivalent replacement of `advance` can keep all three caller checks.

| Change | Work for an exact comparison |
|---|---|
| Only layout, labels, consistent parameter or alias renames, or valid unused bindings | Reuse every implementation check and its domain count. |
| New helper ID or changed helper contract | Check the helper and revisit every dependent caller. An unused helper still needs its own check. |
| Different helper body, same contract determining one answer | Check the replacement. Once it passes, an unchanged caller can rely on the same domain and answer. If the new body is the exact result expression already proved defined on that domain, derive its correctness directly. |
| Different helper body with `ensure true` | Recheck calls since the same guarantee permits different answers. |
| Changed caller or dependency, same public contract determining one answer | Check the candidate against that contract. The prior check already established the same domain and unique public answer. |
| Changed public contract, or potentially changed answers under `ensure true` | Compare both executions, including domains and permitted answers. |

If a helper check fails, the checker replays the callers that relied on its guarantee, including indirect callers. Public failures still take precedence. A helper fault outside the caller's reach still blocks the candidate.

One Apple silicon measurement alternated the `open` and `renamed` diamond snapshots from the [call tests](tests/calls.sh). The edit changes every input name, renames aliases, moves declarations and adds an unused binding. Across 12 warm requests after four initial requests, median time from sending a path to receiving a decision fell from 502 ms to 31 ms. Both versions used a single live session per checker and returned identical decisions. This measurement covers name and binding edits only.

### Session lifetime and limits

The trusted session consists of the adapter and its private copy of `check`. It keeps one established snapshot and a 14,336-byte index. If the index disappears or its checksum changes, the adapter rebuilds it by checking the frozen head again. Editing the original path cannot change the saved source. Failed requests never replace the index.

The private request contains a zero byte, the head bytes, a zero byte, the index and the edit bytes. On initialization both head and index are empty. The checker appends the replacement index only on success. A response beginning with `if` is conditional on the exact head having passed. Never treat a raw conditional response as a verdict.

The source pair fits 32,766 bytes and 958 indexed nodes. A larger byte request returns `unknown input_limit 32766`. The session accepts no saved cache or client-supplied verdict. Exiting discards the working files. Start another session to change the checker or validate a new baseline. The session never writes to the submitted paths or publishes an edit.

## Request and response

One invocation reads one request from stdin. Supply three decimal bytes followed by one source snapshot to `evaluate`. Supply one snapshot for validation or two consecutive snapshots, baseline first, to `check`. Each starts with `(apace 0)`. Both tools consume the entire request. Preserve the input with the response for replay. Offsets are zero-based bytes from the beginning of the **whole request**, including any argument prefix or earlier snapshot.

A completed decision is one line on stdout, including a negative decision. Require process success and a recognized response. Only `established` within the requested scope denotes success for a check. Discard incomplete output after a process or adapter failure.

| Response | Meaning |
|---|---|
| `some n`, `none` | Ordinary option result. |
| `outside_domain` | Public precondition false. No body ran. |
| `fault reason x y z site call` | First fault, entry arguments and expression offset. A nonzero call offset identifies the enclosing call to the helper. |
| `established [exact] public private` | Admitted triples for the export and the sum of the counts for all private functions. The same triple can count once per function. Zero means there are no private functions. |
| `established intent replaced extended changed` | The requested cases are valid against the base. No candidate was checked. |
| `established repair replaced extended changed` | The candidate fulfills every case and preserves the remaining inputs. |
| `refuted expected x y z site wanted actual` | The returned answer differs from the required answer. Values 0–255 encode `some` and 256 encodes `none`. |
| `refuted empty_case offset`, `refuted no_change offset` | The case selects nothing or makes no difference. |
| `refuted reason x y z site call [count]` | First witness in the failing sweep. The optional final count covers every failing triple in that sweep, across all reasons. Omit it if the sweep stopped early. |
| `refuted empty_domain offset`, `refuted interface offset` | No admitted input, or different public ID or export name. |
| `unknown reason position` | Unsupported guarantee, token capacity, or unfinished sweep. For `check_limit` the number counts covered triples. |
| `unknown work_limit x y z 0 0` | A single evaluation exhausted its visit budget. |
| `invalid reason offset` | Input does not match this reader's profile. A declaration error points at the start of the affected program or trailing material. |

`case_fault` identifies an undefined guard or expected value. `overlap` identifies an input selected twice. `case_domain` means the original admission disagrees with the case kind. An invalid header gives `invalid intent` or an expression error.

`call_require` points to the failed requirement and the caller's `call`. `ensure` points to a failed guarantee. `underflow` and `overflow` point to the arithmetic operation. The call offset identifies the immediate call into the failing function, or zero for a fault in the sweep's root. The arguments always belong to that root. The site offset identifies which snapshot and definition to replay. To replay a private sweep in the evaluator, move the export to that function and retain its dependencies.

## Accepted source

Use one exported function and zero or more private functions in any order. All take three named `u8` inputs and return `(option u8)`. A body can start with any number of `(use alias @ID)` bindings before its expression. Aliases are local to the function and must be distinct from each other and its input names. Several aliases can refer to the same ID. Each `call` selects its target by alias.

The bindings must form an acyclic graph. A function can call several functions, share a callee with other callers or call the export. The reader rejects missing targets and cycles anywhere in the graph, including unused bindings and functions unreachable from the export. It checks every expression's arity and types before execution.

- Use the [planner forms](../docs/graph-examples.md#reading-the-notation), bare byte literals, `true`, `false`, `not`, `and`, `or`, `if`, `eq`, `gt`, `ge`, `le`, `add`, `sub`, `some` and `none`. Use `result` only in `ensure` and `call` only in the body. In predicates `sum` takes two bytes and produces the exact value through 510. Executable addition still faults above 255.
- The evaluator runs any well-typed guarantee in this profile. The checker currently proves `true` and `(eq result E)` in either operand order, where `E` is an option expression independent of `result`. A successful comparison proves that `E` is defined on admitted inputs and determines the sole allowed answer. Equality is then defined for every hypothetical answer. `true` permits all 257 options. Other guarantee forms yield `unknown postcondition`. See [a guarantee that passes on the actual answer alone](tests/partial.apace).
- The checker tests every function's requirement on all typed inputs, requires a nonempty domain, and checks the body and guarantee on admitted inputs. Each private function has its own obligation, even when uncalled. Public failures take precedence over private failures. With two snapshots require the same public identity, export, domain, permitted answers and actual answers. A bad baseline execution yields `refuted baseline`. The first failed obligation is sufficient to block the comparison.

## Coverage and limits

`scan` retains source spans, parents and the index after each subtree. `resolve` checks expressions from children to parents. `execute` evaluates arguments in source order and enters only selected branches. A call records its caller and call site, checks the target's requirement, runs its body and checks its guarantee before returning to the caller. Acyclicity means a function can be active only once on a call path. One return record per function and one scratch slot per expression suffice, even when separate branches share a callee. Option payloads are 0 through 255 and absence is 256. Types distinguish options from exact integers.

The checker visits all 65,536 ordered pairs of the first two inputs. For each pair cover the last byte from 0 through 255 with consecutive nonempty intervals. Starting at `z`, represent each numeric value at `z + d` by `base + slope × d`. The evaluator requests just `d = 0`. The checker starts with `0 ≤ d ≤ 255 − z`.

1. Inputs and literals are constant except for the last input, whose slope is one. Addition and subtraction combine slopes exactly. Restrict the interval before a byte leaves range. For a fault, keep only the interval on which the same fault occurs.
2. Keep every comparison outcome constant. For example, if `a ≤ b` and `a` grows faster, cap `d` at `floor((b − a) / (slope_a − slope_b))` using the current values. Subtract one from the numerator for strict order. For equality at the starting point with unequal slopes, cover only that point.
3. Carry the smallest bound through control flow, arguments, requirements and guarantees. Every input covered takes the same path with the same option tags. When comparing two snapshots, intersect their bounds and also restrict equality of the returned values. Advance by exactly the covered width.

Slopes are stored with a bias of 1,048,576. While an interval contains at least two inputs, a byte's slope has magnitude at most 255 because two consecutive values must both fit. Adding or subtracting two such slopes gives a magnitude of at most 510. Once the interval contains one input, further arithmetic records a zero slope. This keeps the bound independent of call depth, even when every function doubles an argument.

One request fits 32,768 bytes and 958 indexed nodes across all inputs. Each opening list and atom uses one node. An execution has a limit of 2,000,000 tree visits. Each sweep admits at most 32,000,000 visits, counting both sides of a comparison. Incomplete coverage cannot establish a claim. A checked counterexample remains a failure even if counting stops.

Fresh checks and two-sided sweeps evaluate one interval at a time. A one-sided session sweep can keep the same scratch array across consecutive intervals with the first byte fixed. Each interval starts at the root requirement with fresh arguments and no pending call. Every value used on the selected path is written again before use. Track the width and admitted count of completed intervals separately from the last answer so a fault still identifies the exact first failing triple. Charge all visits to the same sweep budget. With less than one full execution budget remaining, return to one interval at a time.

The [test oracle](tests/oracle.apace) uses the shared reader and execution results but computes the expected domain, answer and call failure independently with wide arithmetic. It checks every individual triple in each reported interval. The [test driver](tests/run.sh) compares [edit histories](tests/incremental.sh) byte for byte and checks [graph updates](tests/graph.sh) against fresh indexes, including recovery after index loss. The [call tests](tests/calls.sh) cover nested arguments, deep chains, shared callees, transitive changes, cycles and visit limits. The [authoring tool](../apps/author/readme.md#issue-a-task-and-check-a-proposal) checks task permissions separately. General proofs and native translation evidence remain separate work.
