# Private edit benchmark

Replay 100 fixed private edits against the current checkout. The [corpus](cases.txt) contains 50 refactors that should pass and 50 changes that should fail for a specified reason. This tests the authoring tools with scripted proposals. It does not measure an agent's ability to write the edits.

[Build the tools](../../readme.md#build-the-tools) and [apace-author](../../apps/author/readme.md#build) first. From the repository root, run the scoring tests, a five-case smoke test, then the full benchmark.

```sh
.build/benchmark test
.build/benchmark --smoke
.build/benchmark
```

For comparisons, use the same checkout, tool build and machine. Record the CPU, OS, virtualization and competing workload with `--machine`. This example saves a run and enforces its [latency target](../../docs/graph.md#how-to-judge-the-design).

```sh
.build/benchmark --machine 'Apple M4 Pro, macOS arm64, idle' \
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

The corpus concentrates on the supported scalar profile. The scored `input_bits` edit unrolls all eight calls. The [scalar tests](../scalar/tests/run.draft) also swap the operands of its addition and check a seven-iteration counterexample. The comparison reuses the helper proofs for each version. Replacing the shift and masks in `number_at` with multiplication and addition previously hit the work limit and remains outside this workload.

The expected reasons follow the source contracts. For example, returning the larger operand in `smaller` violates its minimum guarantee. Allowing either operand in the contract adds permitted results. Both changes must be rejected.

Each noncomment line gives a source name, a unique private label, the expected outcome and one replacement part. The expected outcome is fixed before execution. A changed answer (`returned`), input domain (`lost`, `gained`), set of allowed results (`added`, `removed`), failed guarantee (`ensure`) and failing expression (`body_fault`) are distinct outcomes. For example, the valid inspector rewrite checks size before subtracting it. The faulty version adds offset and size before guarding against overflow.

The [replay driver](replay.draft) copies or assembles each source once in a private temporary directory. It uses `.build/build-inspect --source` for the inspector and `.build/macos assemble --draft` for the macOS compiler. Each edit starts from the same unmodified copy. The benchmark runs `focus`, submits one `change` at the reviewed snapshot and runs `impact --preserve BASE DRAFT --json`. Both passes use fresh CLI processes in corpus order. The first pass primes files and executables for the warm pass. The benchmark never flushes the OS caches and makes no assumption about an initially cold machine or persistent proof cache.

An acceptance requires a successful check with complete coverage. A rejection requires a refutation of the edited definition with the expected reason and a witness. Its callers may remain unresolved because the refutation already rules out preservation. A timeout, malformed report, pending result or unsupported edit cannot earn credit for a rejection. The warm pass also checks that the draft, checker and outcome agree with the first pass.

## Measurements

The target uses elapsed time on a monotonic clock for the impact command, including process launch, reading and validating both files, and returning the decision. The full edit time starts before focus and ends after interpreting the decision. Both p95 values use nearest rank over every attempted edit. Incorrect and unresolved cases occupy the slowest ranks, so p95 is unavailable if fewer than 95 checks complete correctly. After 30 seconds the benchmark stops the timed command and its workers. It treats an impact report larger than 1 MiB as an error.

Record whether the installed tools and temporary directory share a filesystem. The [verification driver](../scalar/readme.md#how-the-checker-works) can link read-only workers into its private directory on the same filesystem. Otherwise each command copies them. Both paths validate the inputs and recompute the verdicts on each run.

The JSON includes timings in nanoseconds, snapshots, checker identity, affected definition count, tool calls, per-case outcomes and byte counts for the source, focus, proposal, draft and report. Focus size measures context sent back to the agent. The tools still read the full program. There are no retries or human prompts in this scripted workload. Planning, generation time and human review require a separate agent study.

Run the same `low_bits` rewrite with 0, 100 and 900 additional unused private functions to isolate the effect of unrelated source growth.

```sh
.build/benchmark growth
```

This separate probe prints focus, change and impact times and checks that the number of affected definitions stays at four. Its six observations stay outside the 100-edit score.

## From checkout to a reviewed draft

Run three [scripted workflows](authoring.draft) separately from the 100 verification cases.

```sh
.build/benchmark authoring
.build/benchmark authoring --machine 'Apple silicon, macOS, idle' --json
```

| Task | Work measured |
| --- | --- |
| `digit` | Find a nested comparison in the authoring tool with an outline, inspect the expression and replace it. |
| `space` | Edit one helper in the two-file checker, keep the other file byte-identical and reopen the result as a project. |
| `fits` | Assemble the inspector, expose an overflowing range check with a counterexample and submit a corrected body. |

Each workflow starts with checkout files in a private directory. The driver uses the public authoring commands for all edits. It compares canonical records to check that exactly the expected body changed, compiles each draft and runs `impact --preserve`. An incomplete result, unintended edit, incorrect diagnosis or timeout fails the run. The inspector's first draft **deliberately** compiles and then fails verification. Its single retry exercises recovery and says nothing about an agent's failure rate.

The JSON records per-command and total wall time in nanoseconds, first compilation and preservation outcomes and each attempted draft's decision. Each command has an exit code or a separate launch failure or timeout. Untested outcomes are `null`. Total time includes copying or assembling source, inspecting it, editing, reviewing, compiling and verifying.

Both scripted and observed tasks report `tool_calls`, `submissions`, `retries`, `script_calls`, `context_bytes` and `focus_bytes`. The scripted trace records context for each call, including diagnostics, focus output, compiler messages and impact reports. Source streams redirected to files stay out of this count. Focus bytes are the portion returned by focus calls. The scripted driver uses no custom editing scripts.

## Run an agent trial

Print the prompts with `.build/benchmark authoring --prompts`. Give each prompt to a fresh agent with the same checkout, tools and instructions. Keep scripted solutions and other trials out of the agent's context. Use an isolated working copy for each task. Retain the command history and the submitted drafts so another reviewer can check them.

Record one row per trial, including failures, using these fields.

| Field | How to measure |
| --- | --- |
| Task, checkout, machine, model and settings | Record these before starting. Repeat the same set when comparing tool versions. |
| First compilation and preservation | Record pass, fail or untested for the first submitted change. A rejected proposal counts as a failed first attempt. |
| Retries and custom editing helpers | Count submissions after the first and note any code the agent wrote to extract, modify or distribute source. |
| Context and elapsed time | Sum bytes of tool output shown to the agent, including errors. Time from prompt delivery through the final response, including reasoning and retries. |
| Review and outcome | Check the original files and draft scope, recompile and confirm preservation. Record success, incorrect result, unresolved result or timeout, with the first blocking command. |

Report agent outcomes separately. A correct trial must implement the requested edit and preserve behavior and file boundaries. Accept equivalent implementations. A draft that simply leaves the source unchanged fails review.

### Score one observed edit

Convert the reviewed command history into one JSON file per task. For example, this illustrative trace includes a failed submission and a retry.

```json
{
  "task": "digit",
  "outcome": "success",
  "calls": [
    {"command": "focus", "context_bytes": 145},
    {"command": "script", "context_bytes": 12},
    {"command": "replace", "context_bytes": 28},
    {"command": "focus", "context_bytes": 119},
    {"command": "replace", "context_bytes": 0},
    {"command": "check", "context_bytes": 23},
    {"command": "impact", "context_bytes": 1432}
  ]
}
```

```sh
.build/benchmark authoring --observed trial.json --json
```

The [scorer](observed.draft) reads the trace as data. It reports the reviewer's outcome (`success`, `incorrect`, `unresolved` or `timeout`) under `mode: observed`. The example gives 7 calls, 2 submissions, 1 retry, 1 script call and 1,759 context bytes, including 264 from focus.

Count each invocation once, including failures. Record the bytes actually shown to the agent after filtering, including errors. Use zero for entirely redirected output.

| Command | What counts |
| --- | --- |
| `focus` | Any focus view, including outlines and single expressions. |
| `change`, `replace`, `submit` | A proposed edit. Use `submit` for other submission methods. Every submission after the first is a retry. |
| `script` | One run of a custom editing helper, including inline code to find expressions, fix nesting or distribute definitions. |
| `script-submit` | A helper that directly submits a draft. It counts as both a script and a submission in one call. |
| `assemble`, `canon`, `check`, `impact`, `other` | Other work, including verification and review. |

Keep the trace within 1 MiB. Use a plain task name of 1–256 bytes without JSON escapes and whole byte counts totaling at most 4,294,967,295. A successful trial requires at least one submission. A timeout before the first tool call may have an empty call list.
