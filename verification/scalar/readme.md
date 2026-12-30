# Check one scalar function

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

These three functions have `(ensure true)`. A single check establishes that their bodies run without faults on all admitted inputs. It cannot establish that the returned answers implement the intended policy. For that, write a stronger guarantee or compare with a trusted implementation.

## Compare two versions

Try changing the inspector's test for whether a range fits. The draft disallows a range starting at the end of the file, even when the range is empty.

```sh
out=$(mktemp -d)
"$a" focus "$inspect" fits > "$out/focus"
cat "$out/focus"
base=$(awk 'NR == 1 { print $2 }' "$out/focus")
"$a" change "$inspect" > "$out/draft.apace" <<CHANGE
(change $base
  (set fits
    (body (and (gt used offset) (le size (sub used offset))))))
CHANGE
"$a" scalar "$inspect" fits "$out/draft.apace"
```

```text
fits · 79,228,162,514,264,337,593,543,950,336 inputs checked
Answers changed  4,294,967,296
Example  (0, 0, 0)  true -> false
```

There is one changed answer for each possible file length. The comparison returns 1. Selecting `@f2598645df89594f8c859467e670d2cf` instead of `fits` gives the same result. The selection resolves against the original program once. Renaming a function in the draft preserves its ID.

Use `-` for one program on stdin. Add `--json` at the end for a machine-readable report. Counts are decimal integers and can exceed 64 bits. Use an integer-preserving reader.

| Status | Exit | Meaning |
|---|---:|---|
| `established` | 0 | The selected function is valid and any requested comparison established exact preservation. |
| `refuted` | 1 | A required property failed. The report gives an example unless the function admits no input. |
| `unknown` | 1 | An input, operation or resource limit prevented a verdict. |

Usage and missing builds return 2. Host I/O failures may stop the command without a report. Treat only a successful command with an established verdict as a completed check.

## What the report covers

The checker follows the [function validation rules](../../docs/verification.md#deriving-the-required-claims). It checks that the requirement is defined on every typed input and admits at least one. For each admitted input, the guarantee must be defined on **every typed result**, including results the body never returns. The body must be defined and satisfy the guarantee. Fault checks respect the selected branch and short-circuit evaluation. Even an unused `let` initializer must succeed when executed.

The JSON field `checked` counts every typed input. A valid function reports `admitted`. If validation fails, the diagnostic distinguishes requirement faults, empty domains, guarantee faults, body faults and returned values that violate the guarantee. A failed function gets no comparison counts.

For two valid functions, `admitted_after` counts the draft's domain. The other counts follow [exact preservation](../../docs/changes.md#what-preservation-means).

| Field | Count |
|---|---|
| `lost`, `gained` | Inputs admitted only by the original or only by the draft |
| `returned` | Shared inputs with different answers |
| `added_pairs`, `removed_pairs` | Individual input and result combinations newly permitted or newly forbidden on shared inputs |

The findings may overlap. The report gives one witness for the first difference in table order. `failing_inputs` or `failing_pairs` counts that finding. The example uses positional inputs and includes the relevant answers or prospective result. A witness need not be the smallest tuple.

Both programs must compile. Only the selected function gets a behavioral check. This says nothing about other functions, callers, task permissions or native code generation. Source and checker fingerprints help identify a run. Recheck from those sources and the same tool to reproduce the decision.

## Supported source

Select a leaf function with zero to eight `bool`, `u8` or `u32` arguments totaling at most 96 bits and one scalar result. Both versions must have identical argument types in order and the same result type. The argument names may change.

- Literals, variables, `result`, `let`, `if`, `and`, `or`, `not`, `eq`, `le`, `gt`.
- Checked `add`, `sub`, `convert` and exact scalar `as`.
- `band`, `bor`, `bxor`, `bnot`, `shl`, `shr`. The full shift count must be less than the width of the shifted value.

Calls, loops, structured values, multiplication, division and remainder are outside this profile, even in a skipped branch. The rest of the program can use the [full compiler B profile](../../compiler/readme.md#whats-implemented).

## How the checker works

The [host adapter](check.sh) uses the authoring reader and compiler B to validate each complete canonical program. It extracts the selected canonical definition by ID. The private [Apace worker](checker.apace) assumes that validation and the fixed keyword row from the adapter. The worker uses the source expressions directly. Its trust assumptions include the reader, compiler, adapter, decision procedure and [report renderer](report.awk).

1. `scan`, `definition` and `expressions` index the selected source and visit operands before their operators. The guarantee is interpreted twice, with a free result and with the actual answer.
2. `claims` adds the predicates to test. `operation_at` produces a Boolean circuit for each expression. Each word has value bits and a separate fault flag. A conditional propagates only the selected arm's fault. Addition and subtraction propagate carry and borrow one bit at a time.
3. `solve` computes a reduced ordered binary decision diagram for each circuit output. Input and result bits are interleaved from least significant to most significant. A node tests one bit. Equal children collapse. Identical rank and child triples share a node. The cache checks all three operands on every hit.
4. `populations` counts satisfying assignments from children upward, accounting for every skipped rank. Unused bits in the 128-bit space and unused result dimensions contribute exact powers of two, removed by `cardinality`. `witness` follows a satisfying path and assigns zero to skipped bits.

The worker accepts 65,536 request bytes including the keyword row, up to 2,039 indexed tokens and 998 expression slots shared across both functions and both readings of their guarantees. It has 65,536 diagram slots including constants and variables, a 64-entry collision search bound and four million solver steps. A limit yields `unknown`. Some short expressions can exhaust the diagram even when all inputs have a simple answer.

### Reading the implementation

Use `apps/author/apace-author focus verification/scalar/checker.apace solve` to inspect the diagram builder. The following indices are private to this worker.

- `keyword` uses token positions 2 through 26 in the adapter's first row. Expression codes 27 through 31 mean input, constant, alias, fault flag and conjunction with a negated second operand.
- `goal` uses rows 0–6 for original validity and 7–13 for draft validity. Rows 14–16 test lost, gained and common inputs. Rows 17–18 compare answers. Rows 19–22 compare allowed results. `test_row` selects the predicates used for counts and witnesses.
- Each expression reserves 256 wire addresses. Offsets 0–219 hold temporary values, 220–223 propagate faults and 224–255 hold result bits. Unused offsets are skipped. Addresses 0 and 1 are constants and 2–129 hold input and prospective result bits.
- `solve` evaluates each gate as a choice between two diagrams under a third. Job phases 0, 1 and 2 start a choice, resume after its low branch and combine both branches. The node table reserves indices 0–129 for the same constants and variables as the wire table.

Run `verification/scalar/tests/run.sh` after building. The suite includes the three application examples, exact counts up to 39 decimal digits, reached and skipped faults, capacity failures and a comparison against a [native loop](tests/cases.apace) over every pair of bytes.
