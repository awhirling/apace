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

If a helper blocks a check, the caller has status `unknown` and reason `helper`. Read `side` to identify the affected program. The `helper` object gives its ID, label, snapshot, verdict and any example. The same fields appear in the corresponding definition's `result` in an `impact` report.

## How the checker gets the answer

The [structured check](readme.md#check-structured-values) uses extra parameters to represent an arbitrary result. The nested `projection` report describes this internal check. Its counts include those extra choices and its return values are classifications. For `exchange`, the checker considers 65,536 source arrays and 65,536 candidate results per array.

After a refutation, the checker can fix the original arguments and ask which candidate equals the body. That second check recovers the answer in the example. If it reaches a limit, the verdict stands and the report omits unavailable values. A body fault in the projection can also come from evaluating the guarantee. When the second check can distinguish these cases, the report identifies guarantee faults as `post_fault`.
