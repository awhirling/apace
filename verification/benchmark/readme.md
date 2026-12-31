# Private edit benchmark

Replay 100 fixed private edits against the current checkout. The [corpus](cases.txt) contains 50 refactors that should pass and 50 changes that should fail for a specified reason. This tests the authoring tools with scripted proposals. It does not measure an agent's ability to write the edits.

Build [apace-author](../../apps/author/readme.md) first. Use Python 3.8 or newer with the standard library. From the repository root, run the scoring tests, a five-case smoke test, then the full benchmark.

```sh
python3 -B verification/benchmark/test.py
python3 verification/benchmark/run.py --smoke
python3 verification/benchmark/run.py
```

For comparisons, use the same checkout, tool build and machine. Record the CPU, OS, virtualization and competing workload with `--machine`. This example saves a run and enforces its [latency target](../../docs/graph.md#how-to-judge-the-design).

```sh
python3 verification/benchmark/run.py --machine 'Apple M4 Pro, macOS arm64, idle' \
  --json --require-target > /tmp/apace-edits.json
```

A wrong, incomplete or inconsistent decision fails the run. By default the time target is reported separately. With `--require-target`, at least 95 warm checks must also reach a correct decision within 100 ms. The smoke test never scores that target.

## Workload

| Source | Edits | Examples |
| --- | ---: | --- |
| Author | 20 | Token boundaries, valid task modes, private renames |
| Byte compactor and expander | 18 | Character case, whitespace, decimal digits, overflow |
| Complete inspector | 14 | Exact fits, permission bits, alignment, zero-filled sections |
| Scalar checker | 20 | Signature widths, loops, helper calls, contract changes |
| Assembled macOS compiler | 22 | Register selection, addressing, branch limits, instruction sizes |
| Array reversal and caller fixtures | 6 | Write order, allowed results, transitive dependencies |

The corpus concentrates on the supported scalar profile. Two other equivalent rewrites tried during development returned `unknown` and are outside this workload. Replacing the shift and masks in `number_at` with multiplication and addition hit the work limit. Swapping the operands of the loop's addition in `input_bits` hit an expression limit. The scored cases regroup the bit operations and unroll the loop, respectively. A perfect score on this corpus would still leave those gaps.

Each noncomment line gives a source name, a unique private label, the expected outcome and one replacement part. The expected outcome is fixed before execution. A changed answer (`returned`), input domain (`lost`, `gained`), set of allowed results (`added`, `removed`), failed guarantee (`ensure`) and failing expression (`body_fault`) are distinct outcomes. For example, the valid inspector rewrite checks size before subtracting it. The faulty version adds offset and size before guarding against overflow.

The harness copies or assembles each source once in a private temporary directory. Each edit starts from that same unmodified copy. It runs `focus`, submits one `change` at the reviewed snapshot and runs `impact --preserve BASE DRAFT --json`. Both passes use fresh CLI processes in corpus order. The first pass primes files and executables for the warm pass. The harness never flushes the OS caches and makes no assumption about an initially cold machine or persistent proof cache.

An acceptance requires a successful check with complete coverage. A rejection requires a refutation of the edited definition with the expected reason and a witness. Its callers may remain unresolved because the refutation already rules out preservation. A timeout, malformed report, pending result or unsupported edit cannot earn credit for a rejection. The warm pass also checks that the draft, checker and outcome agree with the first pass.

## Measurements

The target uses wall time for the impact command, including process launch, reading and validating both files, and returning the decision. The full edit time starts before focus and ends after interpreting the decision. Both p95 values use nearest rank over every attempted edit. Incorrect and unresolved cases occupy the slowest ranks, so p95 is unavailable if fewer than 95 checks complete correctly. A command that takes more than 30 seconds times out.

The JSON includes timings in nanoseconds, snapshots, checker identity, affected definition count, tool calls, per-case outcomes and byte counts for the source, focus, proposal, draft and report. Focus size measures context sent back to the agent. The tools still read the full program. There are no retries or human prompts in this scripted workload. Planning, generation time and human review require a separate agent study.

Run the same `low_bits` rewrite with 0, 100 and 900 additional unused private functions to isolate the effect of unrelated source growth.

```sh
python3 -B verification/benchmark/growth.py
```

This separate probe prints focus, change and impact times and checks that the number of affected definitions stays at four. Its six observations stay outside the 100-edit score.
