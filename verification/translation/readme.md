# Native write planner checks

Run the [write planner](../../docs/graph-examples.md#planning-a-write) on every admitted triple of bytes. Compare each native answer with both the [reference evaluator](../readme.md) reading the original source and a separate calculation using wide addition.

After [building apace-author](../../apps/author/readme.md#build), run from the repository root on Apple silicon or Linux x86-64.

```sh
verification/translation/run.sh
```

Use `verification/translation/run.sh --keep` to retain the private directory after a successful run. It contains the source snapshots, adapted compiler inputs, compiler, authoring tool, checker, replay program, native executables, build script, target details and results. In that directory, check `artifacts.sha256` with `shasum -a 256 -c artifacts.sha256` or `sha256sum -c artifacts.sha256`. The manifest identifies this run. It provides no authorization or independent guarantee of compiler correctness.

## Coverage

Each row checks all 16,777,216 input triples. For an excluded input the adapter must record exclusion without invoking the planner. Success means that the function returned `some`, including a successful write of zero bytes.

| Snapshot | Native calls | Successes |
|---|---:|---:|
| [Original](../fixtures/base.apace) | 8,421,376 | 2,829,056 |
| [A, also the exact-fit repair](../fixtures/a.apace) | 8,421,376 | 2,829,056 |
| [B](../fixtures/b.apace) | 8,421,376 | 2,829,056 |
| [Shared leaf](../fixtures/diamond.apace) | 8,421,376 | 2,829,056 |
| [Exact fits rejected](../tests/changed.apace) | 8,421,376 | 2,796,160 |
| [Extended domain](../fixtures/extended.apace) | 16,777,216 | 2,829,056 |

The repair changes exactly 32,896 answers. At `6, 3, 3` the original bug gives `none`, while A returns `some(6)`. Extending the domain lets a caller pass a cursor beyond the end and get `none`.

The [combined edits](../fixtures/ab.apace) and the [single wrong answer](../tests/late.apace) fail the source checker. Both are compiled only as negative tests. The checker counts all 5,592,320 failing calls in the combined source. Separate native probes confirm a private precondition failure (exit 68) at `0, 0, 1`, `6, 3, 4` and `255, 255, 1`. The single wrong answer at `6, 3, 4` must trigger the return check (exit 69). Neither fault may produce output. Native probes cover selected inputs of these two rejected programs.

## How to reproduce a comparison

[The driver](run.sh) checks each [pinned fixture](sha256sums) and its exact source verdict. The [adaptation rules](lower.sed) preserve definition IDs, calls, byte operations and runtime checks. Compiler B needs a `run` entry, has scalar equality and lacks the planner's exact `sum`. The test makes the original entry private, compares options by tag and payload, and widens both operands of a specification sum before adding them. The strict refusal test uses an equivalent comparison. These rules cover the listed sources only.

The [native adapter](native.apace) accepts either three raw bytes for one direct call or a batch number from 0 through 7. A batch covers 32 consecutive sizes, every cursor and every count, in that order. It emits a tag and a payload for each triple. `00 00` means excluded, `01 00` means `none` and `02 nn` means `some(nn)`.

With `kept` set to the printed directory, replay the first batch of A and try a direct call.

```sh
set -eu
cd "$kept"
out=$(mktemp -d)
printf '\000' | ./a > "$out/answers"
{ printf '\000\000'; cat "$out/answers" fixtures/a.apace; } > "$out/request"
./replay < "$out/request"
printf '\006\003\003' | ./a | od -An -tx1
```

Expect `matched 2097152 135168 5984` and `02 06`. The counts are typed inputs, admitted inputs and successful writes. The replay request contains the arithmetic rule (0 for ordinary, 1 for strict, 2 for extended), batch number, exactly 4 MiB of answers and the original planner source.

[Replay](replay.apace) is compiled separately with [the evaluator core](../core.apace). It evaluates intervals of counts, expands every result and checks it against both the native stream and the independent size bound. The driver checks exact batch counts using the number of valid cursors and the sum of their available lengths. It substitutes a wrong source, wrong image and wrong arithmetic rule in turn. Corrupting only the last payload must reveal a disagreement at `255, 255, 255`.

A failed comparison stops the run. When available the driver prints the first input, native answer, source answer and arithmetic expectation. Rebuild and compare both sides after any change. The compiler is shared by both executables, and the test adapter is part of the measured program. This exercise covers the [planner milestone](../../docs/compiler-examples.md#checking-the-first-backend) on the current target. It does not establish general translation correctness or qualify a release.
