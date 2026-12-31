# Check Apace changes with Accord

The [refactor command](#prepare-a-refactor) works with snapshots in a local Accord store. A separate [planner exercise](#try-the-planner-in-a-disposable-store) connects [Apace tasks](../../apps/author/readme.md#issue-a-task-and-check-a-proposal) to a local Accord checkpoint. A reviewer can recover the original task, proposal and compared snapshots, rerun the verification and check that the saved candidate matches. **A checkpoint is still a private draft.** Accord has no protected acceptance history in the tested version.

## Check stored programs

Pass snapshot keys directly to the [scalar checker](../scalar/readme.md). Install `accord` on your path or set `ACCORD` to its executable. The following examples check one helper, compare it with its proposed replacement and follow the changes through their callers.

```sh
apace-author scalar --accord "$store" "$base" low_bits
apace-author scalar --accord "$store" "$base" low_bits "$draft" --json
apace-author impact --accord "$store" "$base" "$draft" --json
```

Use `--all` in place of the helper for a single snapshot. Accord verifies each complete snapshot before Apace checks its combined program. These checks leave the project head alone. Report identifiers describe the recovered programs and can be the same for two different file layouts. Use `accord diff` to inspect changes to the layout, ordinary files or executable flags.

## Prepare a refactor

Use `apace-author reconcile --accord` to check a refactor against a newer snapshot. Both keys must name **snapshots**. The draft is a complete program file based on the original snapshot. Pass `-` for standard input. Install Accord on your path or set `ACCORD` to the executable.

If you have checkpoint revisions, first resolve the original revision and the current head. Keep the revision you observed so you can check it again when saving.

```sh
set -eu
export ACCORD=../accord/accord
base_snapshot=$("$ACCORD" resolve "$store" "$project" "$base_revision")
parent=$("$ACCORD" head "$store" "$project")
head_snapshot=$("$ACCORD" resolve "$store" "$project" "$parent")
candidate=$(apps/author/apace-author reconcile --accord "$store" \
    "$base_snapshot" "$head_snapshot" draft.apace)
"$ACCORD" diff "$store" "$head_snapshot" "$candidate"
```

The [command](snapshots.sh) checks the proposal against the base, reapplies it to the newer program and checks the combined result against that program, including affected callers. The usual [scalar limits](../scalar/readme.md#reconcile-a-refactor-with-a-newer-program) apply. Accord places changed parts into the newer snapshot’s source files. Other text, ordinary files and modes stay as they were in that snapshot. Apace recovers the resulting program and checks it against the verified result before printing the snapshot key.

The command never moves a project head. Review the diff and use `--parent "$parent"` if you save a checkpoint. If another writer has advanced the head, repeat the comparison with the newer snapshot before preparing a new save.

## Run the tests

Start at the Apace repository root with [apace-author built](../../apps/author/readme.md#build) and a trusted checkout of [Accord](https://github.com/awhirling/accord) at revision [`58b5d8c`](https://github.com/awhirling/accord/tree/58b5d8c7a08cc36e499fdfddc79b0b486151d6a1f9f7da6a2ad65fa72f33d243) or a compatible later version. The exercise uses Accord's own build script with the [Apace process tools](../../compiler/process/readme.md). It builds a private executable, checks that the compiler, author and Accord sources survive a round trip, then runs the planner and scalar exercises. The command below assumes sibling checkouts.

```sh
verification/accord/tests.sh ../accord
```

The [tests](tests.sh) exercise the concurrent helper rename, the [conflicting edits](../../docs/change-examples.md#acceptance-under-concurrent-edits), an exact-fit repair, a stale parent after a restore, altered replay records and a retry after another save.

The [scalar exercise](refactor.sh) combines a helper rename with an equivalent body edit using [`apace-author reconcile`](../scalar/readme.md#reconcile-a-refactor-with-a-newer-program). It checks out the current snapshot and replaces its one managed file. Comparing the complete snapshot key checks that the binary attachment and executable mode survived. A concurrent save then blocks the stale checkpoint. On the latest program, a separate proposal to inline the old helper fails with a concrete input where the answer changes.

## Try the planner in a disposable store

Use this example only with your own test data. The store keeps the **entire** task, including any attached request, and the proposal. The commands use a private Accord build and a new project containing just one source file.

```sh
set -eu
umask 077
out=$(mktemp -d "${TMPDIR:-/tmp}/accord-example.XXXXXXXX")
mkdir "$out/tree" "$out/store"
compiler/process/build.sh "${APACE_AUTHOR_BUILD:-apps/author/.build}/compiler" "$out/target"
../accord/tools/compile.sh "$out/target" "$out/accord"
export ACCORD="$out/accord/accord" APACE_TASK_DIR="$out/tasks"
a=apps/author/apace-author
bridge=verification/accord/demo.sh
store=$out/store
project=$("$ACCORD" id)
author=$("$ACCORD" id)
cp verification/fixtures/base.apace "$out/tree/planner.apace"
snapshot=$("$ACCORD" snapshot "$store" "$out/tree" --source planner.apace)
"$ACCORD" checkpoint "$store" "$project" "$snapshot" \
    --parent none --author "$author" --event "$("$ACCORD" id)"
base=$("$ACCORD" head "$store" "$project")
```

Issue a task against the canonical program recovered from the base revision. Accord keys contain a space. Quote each key as one argument. The Apace snapshot handle in the focus identifies the exact program bytes.

```sh
"$ACCORD" program "$store" "$snapshot" > "$out/base"
"$a" focus "$out/base" plan_write > "$out/focus"
rev=$(awk 'NR == 1 {print $2}' "$out/focus")
task=$("$a" issue "$out/base" <<EOF
(task remove_guard (base $rev) (mode develop)
  (write plan_write body) (preserve exports))
EOF
)
cat > "$out/change" <<EOF
(change $rev (task $task)
  (set plan_write (body (call step size sent count))))
EOF
```

The issuer chooses the project, original base, current parent, task, author and event. Only the change on stdin comes from the implementation author. Preparing stores a replay record and candidate without advancing the head. Inspect the record, then replay it and compare the saved program with [edit A](../fixtures/a.apace).

```sh
parent=$("$ACCORD" head "$store" "$project")
event=$("$ACCORD" id)
record=$("$bridge" prepare "$store" "$project" "$base" "$parent" "$task" \
    "$author" "$event" < "$out/change")
"$ACCORD" get "$store" "$record"
candidate=$("$bridge" replay "$store" "$record")
"$ACCORD" program "$store" "$candidate" > "$out/verified"
cmp "$out/verified" verification/fixtures/a.apace
test "$("$ACCORD" head "$store" "$project")" = "$parent"
```

If every proposed part already matches, `prepare` reports `Unchanged` on stderr, returns success and prints no key. Skip the remaining commands for an empty key. To save this verified example, pass the **exact record key you reviewed**. Keep that key and the event ID to recover the receipt.

```sh
"$bridge" checkpoint "$store" "$project" "$task" "$record"
"$ACCORD" receipt "$store" "$project" "$event"
"$ACCORD" log "$store" "$project"
```

## What replay establishes

- [The bridge](demo.sh) resolves both revision keys within this project and checks that the base is the parent or its ancestor. Each snapshot must reproduce from just the canonical source at `planner.apace`. Extra files, other paths, split programs and formatting changes are outside this profile.
- `apace-author rebase` checks every write against the issued task at the original base. It resolves concurrent edits and verifies the resulting program against the parent. Exact preservation and issued repair cases are supported. A failed or incomplete check produces no record.
- `replay` loads the retained assignment and proposal, reruns the comparison, reconstructs the whole candidate in a separate store and checks the saved program and record byte for byte. Retain the store and the same author driver, native author and checker binaries. A different tool build can require a new record. Replay can check an old comparison after the current head moves.
- `checkpoint` requires the original task to remain available to the issuer. It repeats replay and submits the record as an Accord note with the exact parent and event. A stale parent blocks a new save even if a restore brought back identical source. Prepare again with the new parent and a fresh event. For a lost reply, retry the original record or retrieve the event receipt.

Keep the assignment, record key, software and local account under issuer control. Keys identify bytes and cannot authenticate a reviewer. Successful replay alone establishes neither approval nor publication. Other writers can still save unverified checkpoints directly with Accord. No command here runs a service or changes a deployment.
