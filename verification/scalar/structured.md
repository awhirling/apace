# Reading a structured counterexample

Suppose a draft changes [exchange](../../docs/fixtures/reverse.apace) to return its input. Run `apps/author/apace-author prove docs/fixtures/reverse.apace exchange DRAFT` to check the edit.

```text
Draft exchange returned [0, 128] for src=[0, 128].
Failed condition  (eq (at result 0) (at src 1))
65,280 failing inputs among 65,536 possible inputs.
```

The guarantee says the first returned byte must be the second input byte. Here it should be 128. The draft returned 0 in that position.

Only 256 arrays have identical bytes. The identity function fails on all the others. For a rejected actual answer, `source_inputs` and `failing_inputs` remove the independent choices of prospective result. The checker omits these counts when input options give some values multiple encodings.

## Using JSON

Add `--json` to read the same example in a script. This excerpt shows the source values.

```json
{
  "status": "refuted",
  "side": "draft",
  "reason": "ensure",
  "example": {
    "input": {"src": [0, 128]},
    "returned": [0, 128],
    "condition": "(eq (at result 0) (at src 1))"
  }
}
```

`example.input` maps argument names to values. Arrays and pairs use lists. Records use field names. An absent option is `null` and a present option is an object such as `{"some":7}`.

The outer `guarantee` and `guarantee_after` fields describe the source contracts. A literal `(ensure true)` appears as `literal_true`. It allows any result, so a successful single check establishes that execution is free of faults on admitted inputs. Other guarantees appear as `expression`, even if they happen to permit every result.

| Reason | How to read the example |
| --- | --- |
| `ensure` | `returned` is the answer rejected by the guarantee. For a conjunction, `condition` identifies the first failing part when available. |
| `returned` | `before` and `after` show the two answers for the same input. |
| `lost`, `gained` | Only one version admits this input. Its answer appears in `before` or `after`. |
| `added`, `removed` | The draft changed whether the guarantee permits `result`. The body may never return that value. |
| `post_fault` | The guarantee fails to evaluate for this input and `result`. |
| `require_fault`, `body_fault` | The requirement or body fails to evaluate on this input. |
| `empty_domain` | No input satisfies the requirement. There is no example. |

If the checker cannot establish a helper or independently refute the caller, the caller has status `unknown` and reason `helper`. Read `side` to identify the affected program. The `helper` object gives its ID, label, snapshot, verdict and any example. The same fields appear in the corresponding definition's `result` in an `impact` report.

## Large byte arrays

Run `apps/author/apace-author prove verification/scalar/tests/windows.apace mismatch --json`. The [fixture](tests/windows.apace) returns the byte at position 4,094 and promises the byte at position 4,095. This input shows why the guarantee fails.

```json
{"d":{"length":4096,"offset":4094,"bytes":[0,128]},"p":4094}
```

To reproduce it, start with 4,096 zero bytes and write the listed bytes at `offset`. The list contains at most eight bytes and ends at the array boundary. A position at or past the end gives an empty list. The other bytes cannot affect the checked function. The report omits source input counts for these arrays. Counts inside `projection` include the entire eight-byte window, even if some positions were unused.

## Safety checks

Run `apps/author/apace-author prove verification/scalar/tests/buffers.apace read_past --json`. Its `example.input` includes the following arguments.

```json
{"src":{"length":1000,"fill":"zero"},"i":2147483648}
```

Use `(fill u32 1000 (u32 0))` for `src`. The index already exceeds the length, so the read fails regardless of what the array holds. For other element types, `"fill":"zero"` denotes false, zero, an absent option or a composite of those values.

Here the nested `projection.label` is `prefix`. The checker found a fault in the part of the function it could evaluate. Its counts only cover that part. A prefix check can refute a function but can never establish one. An example nested under `helper` belongs to the helper alone.

For a loop that only builds a buffer, the projection may include an extra index covering every iteration. Replay the function with the original arguments in `example.input`. The index is internal to the check.

## How the checker gets the answer

The [structured check](readme.md#check-structured-values) uses extra parameters for an arbitrary result when checking an expression guarantee or comparing two versions. The nested `projection` report describes this internal check. Its counts include those extra choices and its return values are classifications. For `exchange`, the checker considers 65,536 source arrays and 65,536 candidate results per array.

Apace can reproduce a failure or recover a changed return value by running the function on the reported inputs, including the bytes in a window. If that fails, it can fix those inputs and ask which candidate equals the body. If neither method recovers the answer, the verdict stands and the report omits unavailable values. A body fault in the projection can also come from evaluating the guarantee. When replay can distinguish these cases, the report identifies guarantee faults as `post_fault`.

## Concrete inputs

When `projection.label` is `concrete`, the checker evaluated the selected function with the arguments in `example.input`. The root requirement was true. The body reached a fault, possibly inside a helper. These examples have no counts of checked or failing inputs.

```sh
apps/author/apace-author prove verification/scalar/tests/buffers.apace ordered_inputs --json
```

Here `{"length":4096,"fill":"zero","first":4294967295}` means `(put (fill u32 4096 (u32 0)) 0 (u32 4294967295))`. The second element is zero. Subtracting the first element from it underflows. A missing `first` leaves the fill unchanged. For `"fill":"max"`, use true for booleans, the largest value of each unsigned type, and these values recursively in pairs, records and arrays. Option inputs are absent in both patterns.

Read `projection.exit` for the fault category. A failed call requirement is 68, a failed helper guarantee is 69, an arithmetic fault is 70 and an invalid index is 71. The checker skips rejected inputs and abandons a trial if an operation is unsupported or the work budget runs out. Completing every trial successfully cannot establish a proof.
