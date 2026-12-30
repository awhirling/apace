# Apace reference evaluator and checker

First native implementation of the [write planner exercise](../docs/bootstrap-stages.md#first-agent-edit). Both programs read Apace source. The [evaluator](evaluate.apace) runs one call. The [checker](check.apace) covers the whole input domain and can compare two public functions under [exact preservation](../docs/changes.md#what-preservation-means).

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

## Request and response

One invocation reads one request from stdin. Supply three decimal bytes followed by one source snapshot to `evaluate`. Supply one snapshot for validation or two consecutive snapshots, baseline first, to `check`. Each starts with `(apace 0)`. Both tools consume the entire request. Preserve the input with the response for replay. Offsets are zero-based bytes from the beginning of the **whole request**, including any argument prefix or earlier snapshot.

A completed decision is one line on stdout, including a negative decision. Require process success and a recognized response. Only `established` within the requested scope denotes success for a check. Discard incomplete output after a process or adapter failure.

| Response | Meaning |
|---|---|
| `some n`, `none` | Ordinary option result. |
| `outside_domain` | Public precondition false. No body ran. |
| `fault reason x y z site call` | First fault, entry arguments and expression offset. A nonzero call offset identifies the enclosing call to the helper. |
| `established [exact] public private` | Counts of admitted triples for the candidate's public function and helper. Zero in the private column means no helper. |
| `refuted reason x y z site call [count]` | First witness in the failing sweep. The optional final count covers every failing triple in that sweep, across all reasons. Omit it if the sweep stopped early. |
| `refuted empty_domain offset`, `refuted interface offset` | No admitted input, or different public ID or export name. |
| `unknown reason position` | Unsupported guarantee, token capacity, or unfinished sweep. For `check_limit` the number counts covered triples. |
| `invalid reason offset` | Input does not match this reader's profile. A declaration error points at the start of the affected program or trailing material. |

`call_require` points to the failed requirement and the caller's `call`. `ensure` points to a failed guarantee. `underflow` and `overflow` point to the arithmetic operation. For a root witness the call offset is zero. The site offset identifies which snapshot and definition to replay. A private sweep supplies the helper's own three arguments. To reproduce a private invocation in the evaluator, isolate that definition and give it an export.

## Accepted source

Use one exported function and optionally one private leaf in either order. Both take three named `u8` inputs and return `(option u8)`. The export can bind the helper by ID with one `use`. Calls take three expressions in order. The reader checks declarations, IDs, all bindings including unused ones, arity and types before evaluation. Order and labels do not choose a callee.

- Use the [planner forms](../docs/graph-examples.md#reading-the-notation), bare byte literals, `true`, `false`, `not`, `and`, `or`, `if`, `eq`, `gt`, `ge`, `le`, `add`, `sub`, `some` and `none`. Use `result` only in `ensure` and `call` only in the body. In predicates `sum` takes two bytes and produces the exact value through 510. Executable addition still faults above 255.
- The evaluator runs any well-typed guarantee in this profile. The checker currently proves `true` and `(eq result E)` in either operand order, where `E` is an option expression independent of `result`. A successful comparison proves that `E` is defined on admitted inputs and determines the sole allowed answer. Equality is then defined for every hypothetical answer. `true` permits all 257 options. Other guarantee forms yield `unknown postcondition`. See [a guarantee that passes on the actual answer alone](tests/partial.apace).
- The checker tests every function's requirement on all typed inputs, requires a nonempty domain, and checks the body and guarantee on admitted inputs. Check the public function first, then each private helper independently. A failed public sweep can stop the decision before private sweeps. With two snapshots require the same public identity, export, domain, permitted answers and actual answers. Compare both public calls, then check both helpers. A bad baseline execution yields `refuted baseline`. The first failed obligation is sufficient to block the comparison.

## Coverage and limits

`scan` retains source spans, parents and the index after each subtree. `resolve` checks expressions from children to parents. `execute` walks the resulting tree in source order, entering only selected branches and saving the public call position while evaluating the helper. A separate scratch slot per expression suffices because the helper cannot call back. Option payloads are 0 through 255 and absence is 256. Types distinguish options from exact integers.

The checker visits all 65,536 ordered pairs of the first two inputs. For each pair cover the last byte from 0 through 255 with consecutive nonempty intervals. Starting at `z`, represent each numeric value at `z + d` by `base + slope × d`. The evaluator requests just `d = 0`. The checker starts with `0 ≤ d ≤ 255 − z`.

1. Inputs and literals are constant except for the last input, whose slope is one. Addition and subtraction combine slopes exactly. Restrict the interval before a byte leaves range. For a fault, keep only the interval on which the same fault occurs.
2. Keep every comparison outcome constant. For example, if `a ≤ b` and `a` grows faster, cap `d` at `floor((b − a) / (slope_a − slope_b))` using the current values. Subtract one from the numerator for strict order. For equality at the starting point with unequal slopes, cover only that point.
3. Carry the smallest bound through control flow, arguments, requirements and guarantees. Every input covered takes the same path with the same option tags. When comparing two snapshots, intersect their bounds and also restrict equality of the returned values. Advance by exactly the covered width.

Slopes are stored with a bias of 1,048,576. An expression tree has fewer than 1,024 nodes. With one level of calls, substitution can contribute fewer than 1,024² input occurrences to one result. The bias covers either sign. Checked byte operations keep their values bounded before further arithmetic.

One request fits 32,768 bytes and 958 indexed nodes across all inputs. Each opening list and atom uses one node. An execution has a limit of 2,000,000 tree visits. Each sweep admits at most 32,000,000 visits, counting both sides of a comparison. Incomplete coverage cannot establish a claim. A checked counterexample remains a failure even if counting stops.

The [test oracle](tests/oracle.apace) uses the shared reader and execution results but computes the expected domain, answer and call failure independently with wide arithmetic. It checks every individual triple in each reported interval. The [test driver](tests/run.sh) assembles inputs and compares responses, including edits in both orders, a weakened guarantee, an unreachable helper failure, and a changed contract that agrees with the wrong body. These tests exercise this profile. General proofs, incremental reuse, task permissions and native translation evidence remain separate work.
