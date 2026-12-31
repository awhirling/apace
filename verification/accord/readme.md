# Check Apace changes with Accord

The [refactor command](#prepare-a-refactor) works with snapshots in a local Accord store. A separate [planner exercise](#try-the-planner-in-a-disposable-store) connects [Apace tasks](../../apps/author/readme.md#issue-a-task-and-check-a-proposal) to a local Accord checkpoint. A reviewer can recover the original task, proposal and compared snapshots, rerun the verification and check that the saved candidate matches. **A checkpoint is still a private draft.** Accord has no protected acceptance history in the tested version.

## Check stored programs

Pass snapshot keys directly to the [scalar checker](../scalar/readme.md). Install `accord` on your path or set `ACCORD` to its executable. The following examples check one helper, compare it with its proposed replacement and follow the changes through their callers.

```sh
apace-author scalar --accord "$store" "$base" low_bits
apace-author scalar --accord "$store" "$base" low_bits "$draft" --json
apace-author impact --accord "$store" "$base" "$draft" --json
```

Use `--all` in place of the helper for a single snapshot. Accord verifies each complete snapshot before Apace checks its combined program. If both inputs name the same snapshot, the command reads it once and uses that verified copy for both inputs. After a refactor it always reads back the saved candidate, even if the key is unchanged. These checks leave the project head alone. Report identifiers describe the recovered programs and can be the same for two different file layouts. Use `accord diff` to inspect changes to the layout, ordinary files or executable flags.

## Check an issued task

For an [exact refactor](../../apps/author/readme.md#assign-a-refactor-in-the-inspector), use `--accord STORE SNAPSHOT` in place of the original file. These commands read the combined program from the store. Issue against the snapshot handle from that focus. A checkout with different whitespace can have a different handle.

```sh
out=$(mktemp -d)
apace-author focus --accord "$store" "$base" low_bits > "$out/focus"
rev=$(awk 'NR==1 {print $2}' "$out/focus")
task=$(apace-author issue --accord "$store" "$base" <<EOF
(task mask (base $rev) (mode develop) (write low_bits body) (preserve exports))
EOF
)
echo "(change $rev (task $task) (set low_bits (body (rem n 16))))" > "$out/change"
apace-author diff --accord "$store" "$base" --task "$task" --json < "$out/change"
apace-author verify --accord "$store" "$base" "$task" < "$out/change" > "$out/draft"
apace-author rebase --accord "$store" "$base" "$head" "$task" < "$out/change" > "$out/combined"
```

`rebase --accord` prints canonical source. It leaves the store and project head unchanged. For an unscoped comparison or merge, `impact` and `reconcile` also accept `--preserve` before `--accord` or `--project`.

## Share a base revision

Give each agent the same Accord project and checkpoint revision, plus a separate issued task. Use `--project STORE PROJECT BASE_REVISION` in place of the source file for `focus`, `issue`, `propose`, `verify` and `diff --task`. These commands always read the original revision, even after another agent saves a checkpoint. Keep the issued tasks available in the same `APACE_TASK_DIR`.

For example, one agent can rename `low_bits` while another rewrites its body. The second agent continues to use the name from the original focus.

```sh
set -eu
out=$(mktemp -d)
apace-author focus --project "$store" "$project" "$base_revision" low_bits > "$out/focus"
cat "$out/focus"
rev=$(awk 'NR==1 {print $2}' "$out/focus")
task=$(apace-author issue --project "$store" "$project" "$base_revision" <<EOF
(task rewrite (base $rev) (mode develop) (write low_bits body) (preserve exports))
EOF
)
echo "(change $rev (task $task) (set low_bits (body (rem n 16))))" > "$out/change"
apace-author rebase --project "$store" "$project" "$base_revision" "$task" \
    < "$out/change" > "$out/keys"
{
    IFS= read -r parent
    IFS= read -r current
    IFS= read -r candidate
} < "$out/keys"
"${ACCORD:-accord}" diff "$store" "$current" "$candidate"
```

`rebase --project` checks the issued scope and verifies the combined program against the current head. It keeps the newer source layout and attachments, imports the candidate and reads it back before printing the three keys. Conflicting writes and failed checks produce no candidate. **The project head stays unchanged.** After review, use the returned parent for the [checkpoint](#work-from-an-earlier-revision). If another writer wins, repeat the rebase and review.

The task identifies the original program and permitted writes. Keep the store, project and revision with the assignment. Different revisions or projects can contain the same program.

## Prepare a refactor

Use `apace-author reconcile --accord` to check a refactor against a newer snapshot. Both keys must name **snapshots**. The draft is a complete program file based on the original snapshot. Pass `-` for standard input. Install Accord on your path or set `ACCORD` to the executable.

```sh
candidate=$(apace-author reconcile --accord "$store" "$base_snapshot" "$head_snapshot" draft.apace)
accord diff "$store" "$head_snapshot" "$candidate"
```

The [command](snapshots.sh) checks the proposal against the base, reapplies it to the newer program and checks the combined result against that program, including affected callers. The usual [scalar limits](../scalar/readme.md#reconcile-a-refactor-with-a-newer-program) apply. Accord places changed parts into the newer snapshot’s source files. Other text, ordinary files and modes stay as they were in that snapshot. Apace recovers the resulting program and checks it against the verified result before printing the snapshot key.

## Work from an earlier revision

Use `--project` when the base is a checkpoint revision. Accord retrieves both snapshots and the current revision from one verified history. These commands compare a helper and all affected callers with the current project. Specify the helper by its name at the base or by ID.

```sh
apace-author scalar --project "$store" "$project" "$base_revision" low_bits --json
apace-author impact --project "$store" "$project" "$base_revision" --json
```

To bring a refactor forward, supply the draft you wrote against the original revision. A successful check prints three keys on separate lines. Keep them together so the candidate can only be used with the parent you checked.

```sh
set -eu
export ACCORD=../accord/accord
keys=$(apps/author/apace-author reconcile --project "$store" "$project" "$base_revision" draft.apace)
{
    IFS= read -r parent
    IFS= read -r current
    IFS= read -r candidate
} <<EOF
$keys
EOF
"$ACCORD" diff "$store" "$current" "$candidate"
```

These commands leave the head unchanged. Review the diff and use `--parent "$parent"` when saving a checkpoint. If another writer advances the head, repeat the comparison before preparing a new save. Each command takes a fresh view of the project.

## Run the tests

Start at the Apace repository root with [apace-author built](../../apps/author/readme.md#build) and a trusted checkout of [Accord](https://github.com/awhirling/accord) at revision [`0b5bf3d`](https://github.com/awhirling/accord/tree/0b5bf3d45f324900eb63ca7617f5f6ba60de5d1577366fa541152666b415da0a) or a compatible later version. The exercise uses Accord's own build script with the [Apace process tools](../../compiler/process/readme.md). It builds a private executable, checks that the compiler, author and Accord sources survive a round trip, then runs the planner and scalar exercises. The command below assumes sibling checkouts.

```sh
verification/accord/tests.sh ../accord
```

The [tests](tests.sh) exercise the concurrent helper rename, the [conflicting edits](../../docs/change-examples.md#acceptance-under-concurrent-edits), an exact-fit repair, a stale parent after a restore, altered replay records and a retry after another save. The [shared revision test](concurrent.sh) checks two issued tasks on a split program. Run it separately with `ACCORD=../accord/.build/accord verification/accord/concurrent.sh` if Accord is already built.

The [scalar exercise](refactor.sh) combines a helper rename with an equivalent body edit using [`apace-author reconcile`](../scalar/readme.md#reconcile-a-refactor-with-a-newer-program). It checks the draft against a project revision and against the same snapshots directly. Comparing the complete snapshot key checks that the binary attachment and executable mode survived. A concurrent save then blocks the stale checkpoint. On the latest program, a separate proposal to inline the old helper fails with a concrete input where the answer changes.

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
