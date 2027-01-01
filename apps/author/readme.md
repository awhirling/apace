# apace-author

Inspect one function, [replace an expression](select.md) or [edit a split program](#edit-a-split-program). The tool leaves the original sources untouched. Redirect file drafts to **a different file**.

## Build

First [build the tools](../../readme.md#build-the-tools). From the repository root, run `.build/build-author .build/c2` to rebuild after editing the author, package or verification sources. It installs the native commands in the checkout. A copy of C2 and its workers live in `apps/author/.build`. Set `APACE_AUTHOR_BUILD` to an absolute directory for both build and use to keep those workers elsewhere.

The first compilation runs the supplied executable at its original path. The build checks that the staged copy still matches before using it for the remaining steps. For [failed-build tests](../../tests/tools.draft), use a test-owned executable. macOS can reject a copy of a system executable launched from a temporary directory.

## Try an edit

The [example](tests/flip.draft) inverts one byte. It uses `(fn invert ...)` to declare a helper, `(call invert entry)` to call it, and `$cell` to refer to a record type. Start by assigning permanent IDs. Save this output as the baseline. Initializing the same unnamed draft a second time creates different identities.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
"$a" init apps/author/tests/flip.draft > "$out/flip.apace"
"$a" check "$out/flip.apace"
"$a" build "$out/flip.apace" "$out/flip"
printf A | "$out/flip" | od -An -tx1
"$a" focus "$out/flip.apace" invert > "$out/focus"
cat "$out/focus"
```

The inverter prints one byte, `be` in hex. `build` accepts readable or canonical source and creates an executable for the current host. Choose a new output path in an existing directory. On Apple silicon this step also links and checks the signature. Only run programs you trust.

The first line of the focus contains a snapshot handle. Keep it with the context you read. Replace the helper body with an equivalent expression using exclusive OR. The existing contract and ID carry over.

```sh
read -r tag base rest < "$out/focus"
"$a" change "$out/flip.apace" > "$out/draft.apace" <<EOF
(change $base
  (set invert
    (body (bxor (field entry value) 255))))
EOF
"$a" check "$out/draft.apace"
"$a" format "$out/draft.apace"
```

If the original file has changed, even just its whitespace, `change` fails. Read the new focus and reconsider the edit. For a task with a saved base, you can [recheck concurrent edits](#recheck-concurrent-edits). Neither command publishes a result.

## Edit a build target

From the checkout root, use `targets` to list the commands in [apps/programs](../programs) and [bootstrap/commands](../../bootstrap/commands). Supply a repository-relative draft path to find the commands that include it. Use `--target COMMAND` in place of a file for `list`, `focus`, `callers`, `canon`, `check`, `change` and `replace`.

This example changes the output stream of one diagnostic in an isolated draft.

```sh
set -eu
a=apps/author/apace-author
tmp=$(mktemp -d)
"$a" targets apps/author/driver.draft
"$a" focus --target apace-author problem --expression let:written > "$tmp/view"
cat "$tmp/view"
read -r tag base rest < "$tmp/view"
echo '(call cli_print (u32 1) message)' |
  "$a" replace --target apace-author problem let:written "$base" --out "$tmp/edit"
diff -u apps/author/driver.draft "$tmp/edit/apps/author/driver.draft" || test "$?" = 1
```

The author reads the command's sources in build order and includes the shared command helpers and process library as read-only context. The snapshot covers the command, file paths, original bytes and resolved program. Reordering inputs or changing whitespace invalidates an earlier proposal. The [build's ID rules](../../bootstrap/readme.md#definition-ids-in-command-builds) apply, including specialization for `lower-forms`.

For multiple edits, send a normal proposal to `change --target COMMAND --out NEW_DIR`. Set a body, contract, export or record shape by name or ID. For additions, append `--into PATH.draft` with an existing path listed by `targets`. Renaming a named definition changes its generated ID, so the editor rejects label changes. For an intentional rename, [pin the existing ID](../../bootstrap/readme.md#definition-ids-in-command-builds) first and update the source and its callers together.

Both editing commands reassemble and compile the candidate before creating the output directory. It contains the listed drafts under their original relative paths. Review the differences and apply only the intended changes. Use `check --target COMMAND` on other commands that share an edited file, then run the component's behavior tests.

## Edit a split program

Pass a directory when its top-level `*.apace` files form one program. Each source holds complete definitions with permanent IDs. Any file can start with `(apace 0)`. The tool ignores subdirectories, hidden files and other extensions. Use regular files with names free of control characters.

This example changes one expression in a two-file project. The outline lists the root and its three operands. The replacement keeps the same behavior.

```sh
set -eu
a=apps/author/apace-author
dir=$(mktemp -d)
mkdir "$dir/src"
sed -n '1,2p' docs/fixtures/reverse.apace > "$dir/src/helper.apace"
tail -n 1 docs/fixtures/reverse.apace > "$dir/src/main.apace"
"$a" focus "$dir/src" exchange --outline
"$a" focus "$dir/src" exchange --expression 0.2 > "$dir/view"
cat "$dir/view"
read -r tag base rest < "$dir/view"
echo '(let left (at src 0) left)' |
    "$a" replace "$dir/src" exchange 0.2 "$base" --out "$dir/draft"
cmp "$dir/src/main.apace" "$dir/draft/main.apace"
diff -ru "$dir/src" "$dir/draft" || test "$?" = 1
```

For several edits, send the usual proposal to `change DIR --out NEW_DIR`. Use `--into NAME.apace` to put all additions in a named existing or new file. For a program with generated or library definitions, add `--context FILE` immediately after the directory on every command. Context is available for resolution and checking and remains read-only.

The snapshot covers file names, original bytes and context. A rename or whitespace edit invalidates an earlier proposal. The [project reader](project.apace) tracks boundaries through nested forms and quoted text. The [project command](project.draft) places each changed part by ID, keeps unrelated text unchanged and checks that reassembly produces the exact proposed program. Directory edits also compile before publishing a new directory containing only the managed sources. Run the component's behavior tests before adopting the draft.

`list`, `focus`, `callers`, `canon` and `check` also accept directories. The combined input, including separators, must fit 4 MiB before expansion. Ordinary authoring and compiler limits still apply. For independent assignments from one Accord revision, use [scoped tasks and rebase](../../verification/accord/readme.md#share-a-base-revision).

## Commands

| Command | Result |
|---|---|
| `bytes LENGTH` | Read up to 252 bytes from stdin and print a zero-padded byte array expression. |
| `init FILE` | Assign fresh IDs where omitted, resolve named references and print canonical source. Existing IDs stay intact. |
| `run [--watch] FILE` | [Run a stateful program](live/readme.md) on lines from stdin. Use `--watch` to reload edits, [migrate state](live/readme.md#change-the-state-record) and [finish pending writes](live/readme.md#reload-a-writer). |
| `list FILE` | Show the snapshot and every definition's kind, label and ID. |
| `targets [PATH.draft]` | List build commands and their editable inputs. |
| `callers FILE TARGET` | List direct and transitive callers of a function and identify unused aliases. |
| `focus FILE TARGET [TASK]` | Show one definition, its dependencies' contracts and relevant record shapes. Include the task's grants and preservation rule when supplied. |
| `focus FILE TARGET ... --shared` | Show several targets with one copy of each dependency. Use `--contract` or `--body` to request just those parts. |
| `focus FILE TARGET --outline [PATH]` | List immediate operands and paths. Use `--expression PATH` to see a subtree. [Select by name](select.md#select-by-name) with `let:NAME` or `call:NAME`. |
| `focus FILE TARGET … --limit BYTES` | [Limit an unscoped view](select.md#limit-a-view) to 128–4,194,304 bytes. The snapshot and an omission count remain visible when the view is shortened. |
| `replace FILE TARGET PATH SNAPSHOT` | Read a single replacement expression and print the canonical draft. |
| `change FILE` | Read an unscoped edit from stdin and print a canonical draft. |
| `scalar FILE TARGET [DRAFT] [--json]` | Check a scalar function on all inputs, optionally comparing it with the same ID in a second program. |
| `prove FILE TARGET [DRAFT] [--json]` | [Check a function with structured values](../../verification/scalar/readme.md#check-structured-values) or compare two versions. |
| `package [--lock] ROOT [DEPENDENCY ...]` | [Build a local package](../package/readme.md) or print a proposed dependency lock. |
| `scalar FILE --all [--json]` | [Check every scalar signature](../../verification/scalar/readme.md#check-all-scalar-functions) and list failures and incomplete checks by ID. |
| `impact [--preserve] FILE DRAFT [--json]` | Compare edited functions and their callers. Use [`--preserve`](../../verification/scalar/readme.md#preserve-unchanged-callers) to infer preservation of unchanged callers in pure programs. |
| `issue FILE [--request PATH]` | Read an issuer's task from stdin, resolve the grants and save the task. Print its version. Optionally retain the original request and clarifications from a file. |
| `propose FILE TASK` | Read a change from stdin, check every write against the issued version and print a canonical draft. |
| `diff FILE DRAFT [--json]` | Compare two [planner programs](../../verification/readme.md#accepted-source) and explain the verified changes. |
| `diff FILE --task TASK [--json]` | Read a scoped change from stdin. Report its effects and whether they match the task. |
| `adopt FILE REVIEWED TASK REPORT` | Record the issuer’s approval of a complete planner comparison under an existing task. |
| `verify FILE TASK` | Check a [pure stream refactor](#assign-a-refactor-in-the-inspector) or [planner task](../../verification/readme.md#accepted-source) against the issued writes and behavior. Print the draft only on success. |
| `verify FILE TASK --adopt ADOPTION` | Recheck the proposal against the approved behavior and original write scope. |
| `reconcile [--preserve] BASE HEAD DRAFT` | [Reapply a refactor](../../verification/scalar/readme.md#reconcile-a-refactor-with-a-newer-program) to a newer program and check the result. |
| `scalar --accord STORE SNAPSHOT TARGET [DRAFT_SNAPSHOT] [--json]` | [Check a stored program](../../verification/accord/readme.md#check-stored-programs) or compare a function across snapshots. Use `--all` for a single snapshot. |
| `impact --accord STORE BASE_SNAPSHOT DRAFT_SNAPSHOT [--json]` | Check edited definitions and their callers in two stored programs. |
| `reconcile --accord STORE BASE_SNAPSHOT HEAD_SNAPSHOT DRAFT` | [Prepare a refactor in Accord](../../verification/accord/readme.md#prepare-a-refactor) while keeping the newer source layout and attachments. |
| `scalar --project STORE PROJECT BASE_REVISION TARGET [--json]` | Compare a helper at the base revision and the current head. |
| `impact --project STORE PROJECT BASE_REVISION [--json]` | Check the affected definitions between that revision and the current head. |
| `reconcile --project STORE PROJECT BASE_REVISION DRAFT` | [Check a refactor against the current head](../../verification/accord/readme.md#work-from-an-earlier-revision) and print the parent revision, current snapshot and candidate snapshot. |
| `rebase BASE HEAD TASK` | Read the original scoped change, reconcile its writes with the current program, and check the combined draft. |
| `rebase --project STORE PROJECT BASE_REVISION TASK` | Check a scoped change against the current head and print its parent revision, head snapshot and candidate snapshot. |
| `format FILE` | Print indented source. |
| `compact FILE` | Print indented source with short byte arrays written as quoted text. |
| `canon FILE` | Print the single ID-sorted stream that compiler C reads. |
| `check FILE` | Compile that stream with C, discard the product and report any error against the original source. |
| `build FILE OUTPUT` | Compile and save a native executable without running it. Fails if the output already exists. |

Use `-` for one file when the command doesn't already read a task or change from stdin. A target can be a unique label or a full `@ID`. When two definitions share a label, use `list` to find the right ID. The name after `use` is local to that body. For example, `(use flip exchange)` binds `(call flip input)` to the definition whose handle is `exchange`.

## Name constants and packet fields

In a named draft, declare constants and fixed byte layouts alongside functions. Both `apace-author init` and `apace-process --init` resolve them before assigning IDs. Keep the draft if you want to revise the declarations. The initialized program contains the expanded literals and array operations, with no runtime getters.

```lisp
(const packet_size u32 488)
(const retry_code u8 1)
(layout event (const packet_size)
  (event_id 301 32)
  (action 485 1)
  (unchanged 486 1)
  (retry 487 1))
(layout decision (const packet_size) (prior_request 301 32))
```

Use `(const retry_code)` in an expression or contract, and `(array u8 (const packet_size))` for a fixed array. Types are `u8`, `u32` and `bool`. Numeric constants can use `add`, `sub`, `mul` and other constants of the same type. The reader checks forward references, cycles and range errors, including unused declarations.

Each layout field declares its byte offset and width. Gaps are allowed. Every field must have a unique name, a positive width and a disjoint range inside its layout. Two layouts can give the same byte different meanings. Read sizes and positions with `(size_of event)`, `(offset event action)` and `(width event event_id)`.

Use `(byte_at event event_id packet 0)` to read the first byte of the ID or `(byte_put event retry packet 0 (const retry_code))` to update the retry flag. The field-relative index must be a compile-time unsigned constant within the field. The compiler checks the exact packet array type. See the [complete packet example](tests/layout.draft).

Use [`let*`](select.md#write-a-sequence-of-bindings) to bind successive values in a draft, proposal or replacement. It expands to nested `let` expressions. The author checks for reserved names in the original input before compilation and reports conflicts together with their line and column. A missing parenthesis includes the last edit or open form when available. A malformed proposal or unresolved call can stop processing earlier.

## Reuse a function at several array lengths

Use a [length template](../../compiler/c/readme.md#constants-and-array-lengths) and give each instance a name. Use `apace-author init` or `apace-process --init` on the draft. For a program that already has IDs, `canon`, `check` and `build` also accept declarations. The compiler checks the concrete functions. Keep the original declarations for future edits and use the expanded program with `focus` and `change`.

```sh
apps/author/apace-author init apps/author/tests/sizes.draft > "$work/sizes.apace"
apps/author/apace-author focus "$work/sizes.apace" read_header
```

The [draft](tests/sizes.draft) uses an index record, a length parameter and a byte literal. Expansion happens before IDs are assigned. Reuse the ID-bearing form of each instance when references need to remain stable.

## Prepare a short byte array

Write `(bytes 6 "Hi\n")` in a draft, saved source or unscoped change to start a six-byte array with `Hi` and a newline. The remaining three bytes are zero. The first number is the **array size**. Keep track of how many bytes to write separately.

Use printable ASCII and the escapes `\n`, `\r`, `\t`, `\"`, `\\` or `\xHH` for any byte in hex. For example, `(bytes 3 "A\x00B")` includes a zero between the letters. The length is a decimal number from 0 to 4294967295 without leading zeros. The decoded text must fit the array and contain at most 252 bytes.

`init`, `change` and `canon` expand the first example to the following compiler input.

```lisp
(put (put (put (fill u8 6 0) 0 72) 1 105) 2 10)
```

For binary input you can generate the same expression directly.

```sh
printf 'Hi\n' | apps/author/apace-author bytes 6
```

Use `compact` on the whole program to get short initializers back. If the source already has quoted arrays, `format` and `focus` use the short form too. Trailing zeros can disappear from the text because the array size preserves them. A snapshot still names the exact file you read. Use `canon` for tools that consume the expanded syntax, including compiler C. The planner task profile has its own [accepted source](../../verification/readme.md#accepted-source).

Each nonzero byte adds one nested `put`. The 252-byte limit leaves room for `change`, `set`, `body` and `fill` within the 256-list limit. A deeper expression may need a shorter prefix. Reader limits apply to the expanded source too. Run `check` on the complete program to validate types and compiler limits.

## Find callers

Before tightening a helper’s contract, check which functions depend on it.

```sh
apps/author/apace-author callers compiler/b.apace digit_value
```

In this example `atom` calls `digit_value` directly and `compile` calls it through `atom`. Each caller appears once, with `direct` taking precedence over `transitive`. The report resolves aliases by ID and counts calls in every branch. An `unused` row names a function and the alias it declares for the target but never calls.

Use a full `@ID` for ambiguous labels. The first line carries the same snapshot as `focus`, ready for `change`.

## Check a function

To [follow a whole change through its callers](../../verification/scalar/readme.md#follow-a-change-through-its-callers), use `apace-author impact FILE DRAFT [--json]`. It reports which affected functions kept their behavior, which changed and where the checker could not reach a verdict.

The inspector checks whether a byte range fits within a file. Verify the subtraction in `fits` for every possible combination of file length, offset and size.

```sh
apps/author/apace-author scalar apps/inspect/inspect.apace fits
```

This proves the subtraction is safe and the result agrees with the contract's overflow-checked end offset. [Compare it with a draft](../../verification/scalar/readme.md#compare-two-versions) that rejects an empty range at the end of a file.

The scalar checker also [follows calls to other scalar functions](../../verification/scalar/readme.md#follow-calls-through-the-compiler). It checks each helper on its own inputs before checking how the caller uses it. If a helper cannot be verified, the report identifies that helper and leaves the caller's verdict open.

## See what changed

Compare the [buggy planner](../../verification/tests/changed.apace) with the [fixed draft](../../verification/fixtures/a.apace). No task is needed.

```sh
a=apps/author/apace-author
"$a" diff verification/tests/changed.apace verification/fixtures/a.apace
```

```text
plan_write(size, sent, count) · exact
16,777,216 inputs checked. 32,896 changed.
Both versions accept the same inputs.
Required and returned results changed for 32,896 inputs (sent + count = size).
  none -> some(size)
  Example  (0, 0, 0)  none -> some(0)
8,388,480 admitted inputs are unchanged.
```

The checker verifies the condition in both directions. Every exact fit changed, including empty writes at the end, and every other answer stayed the same. If it cannot express a difference with a verified condition, it gives a count and an example.

Try `"$a" diff verification/fixtures/base.apace verification/tests/weaker.apace`. Every answer stays the same, but the draft allows 256 more results on each accepted input. The report gives an example of a newly allowed result. It also lists callers affected by helper edits, even when the export behaves identically.

Add `--json` for [replayable findings](../../verification/readme.md#behavioral-diffs). A complete comparison returns zero even if the behavior changed. Incomplete comparisons and faults return nonzero. A report never publishes a draft.

If a draft came first, the issuer can [approve its verified behavior](../../verification/adoption/readme.md) with `adopt`. An implementation author can then rewrite it within the same task. Each rewrite must preserve the reviewed inputs, permitted results and actual answers. A weaker guarantee counts as a change even when every answer agrees.

## Assign a refactor in the inspector

The inspector accepts an empty range at the end of a file. Give an agent permission to rewrite the bounds check while protecting that answer and every other one.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
export APACE_TASK_DIR="$out/tasks"
.build/build-inspect --source > "$out/base"
"$a" focus "$out/base" fits > "$out/focus"
cat "$out/focus"
read -r tag rev rest < "$out/focus"
task=$("$a" issue "$out/base" <<EOF
(task bounds (base $rev) (mode develop) (write fits body) (preserve exports))
EOF
)
"$a" focus "$out/base" fits "$task"
cat > "$out/proposal" <<EOF
(change $rev (task $task)
  (set fits (body (and (le size used) (le offset (sub used size))))))
EOF
"$a" diff "$out/base" --task "$task" --json < "$out/proposal"
"$a" verify "$out/base" "$task" < "$out/proposal" > "$out/verified"
echo "(change $rev (set fits (label range_fits)))" | "$a" change "$out/base" > "$out/head"
"$a" rebase "$out/base" "$out/head" "$task" < "$out/proposal" > "$out/combined"
```

At issuance the tool compiles the complete program. It resolves each grant to an ID and checks the starting contract of each function open to a body or contract edit. The report on stderr names the selected scalar or structured check. An unsupported check, failed contract or process import stops issuance. A label-only grant needs no contract proof. Keep the saved base and the task version together.

`propose` checks the writes. `diff --task` also reports the decision and affected definitions. `verify` prints a program only after establishing that each affected export preserves admission, allowed results and returned answers. In this example the checker covers every triple of 32-bit inputs to `fits`. Six callers retain their behavior by [preservation](../../verification/scalar/readme.md#preserve-unchanged-callers). Their own contracts could still have faults.

Private helpers can change behavior. If the checker cannot establish local equivalence, it validates the affected private functions in the draft and compares the affected exports directly. For example, the [parity program](tests/parity.apace) returns only the lowest bit. Changing its helper’s mask from 15 to 1 changes 224 private answers and preserves every exported answer. A mask of 2 fails.

`rebase` checks the original proposal and the candidate at the newer head. A conflicting write, changed export, failed contract or incomplete check leaves stdout empty. The [inspector test](../../verification/scalar/tests/application.draft) also tries a matching contract and body that refuse the exact end of a file. The report shows the local difference at `(0, 0, 0)`. The export comparison remains unknown, so the command emits no program.

These tasks allow exact refactors of existing functions in pure streams. Repair cases and `adopt` are specific to planners. Verification grants no approval to publish. You can also [run the same commands on Accord snapshots](../../verification/accord/readme.md#check-an-issued-task).

## Issue a task and check a proposal

In [planner edit A](../../docs/graph-examples.md#two-edits-against-the-same-snapshot), the issuer allows the agent to remove a guard from `plan_write`. The agent can see the helper's contract in focus. It only has permission to change the caller's body.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
export APACE_TASK_DIR="$out/tasks"
src=verification/fixtures/base.apace
"$a" focus "$src" plan_write > "$out/base"
read -r tag base rest < "$out/base"

task=$("$a" issue "$src" <<EOF
(task remove_guard
  (base $base)
  (mode develop)
  (write plan_write body)
  (preserve exports))
EOF
)
"$a" focus "$src" plan_write "$task"
```

Keep the version returned by `issue` with the assignment. The agent quotes that version in its proposal. The caller supplies the expected version independently on the command line.

```sh
"$a" verify "$src" "$task" > "$out/draft.apace" <<EOF
(change $base
  (task $task)
  (set plan_write (body (call step size sent count))))
EOF
cmp "$out/draft.apace" verification/fixtures/a.apace
```

The first [task profile](../../docs/changes.md#scope-and-intent) supports Develop mode with exact preservation of exports. Use the clause order above with one or more `(write TARGET PART ...)` clauses. Grant `label`, `contract` or `body` on existing functions. For edit B, a separate issuer grant of `(write advance contract body)` covers both replacements. Each part may appear only once per target, even when one clause uses the label and another uses the ID.

The tool resolves grants to IDs at issuance. References, renames and visible dependencies never expand them. A redundant write still needs permission. A single forbidden write rejects the entire proposal without printing a draft. Export edits, record edits, additions and removals are outside this profile. Keep the original base with the task.

Use `propose` to inspect a draft after checking write permissions alone. A task can allow both A and B as writes even though the combined draft fails `verify`. Without repair cases, `verify` requires exact preservation of the export.

### Recheck concurrent edits

Continue with the base and task above. While the author removes the guard, someone else renames the helper. The two edits can coexist.

```sh
cat > "$out/remove.change" <<EOF
(change $base
  (task $task)
  (set plan_write (body (call step size sent count))))
EOF
"$a" change "$src" > "$out/head.apace" <<EOF
(change $base (set advance (label add_bytes)))
EOF
"$a" rebase "$src" "$out/head.apace" "$task" < "$out/remove.change" > "$out/combined.apace"
"$a" list "$out/combined.apace"
```

The result keeps `add_bytes` and removes the guard. Try the same proposal on [edit B](../../verification/fixtures/b.apace), which tightens the helper’s precondition.

```sh
"$a" rebase "$src" verification/fixtures/b.apace "$task" < "$out/remove.change"
```

This command fails. The first invalid call occurs at `(0, 0, 1)` and 5,592,320 inputs fail. Neither change alone has that problem.

The author resolves every write and call against the saved base. For each written part it keeps a matching head value, replaces an unchanged part or reports a conflict. It checks the candidate against the head, including new callers. An already applied proposal prints the canonical head and reports `unchanged` on stderr. A conflict or incomplete check returns nonzero with no draft.

The [planner profile](../../verification/readme.md#accepted-source) supports exact tasks and the repair cases below. Repairs currently require an unchanged public contract and exact agreement on **all** starting inputs, even outside the repair. Adopted decisions need a fresh review on a new base. Keep the head fixed when using the result. If another edit lands, rerun the comparison.

With a separate Accord checkout you can [save a local checkpoint and replay the comparison](../../verification/accord/readme.md). That exercise checks the parent again when saving. It supports one canonical planner file.

### Verify a bug fix

The [buggy planner](../../verification/tests/changed.apace) refuses writes that exactly fill a buffer. Its contract makes the same mistake. Ask for the [exact-fit repair](../../docs/change-examples.md#authorizing-an-exact-fit-repair) and keep every other input protected.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
export APACE_TASK_DIR="$out/tasks"
src=verification/tests/changed.apace
"$a" focus "$src" plan_write > "$out/base"
read -r tag base rest < "$out/base"
task=$("$a" issue "$src" <<EOF
(task repair_exact_fit
  (base $base)
  (mode develop)
  (write plan_write contract body)
  (preserve exports)
  (replace plan_write
    (when (eq (sum sent count) size))
    (expect (some size))))
EOF
)
"$a" focus "$src" plan_write "$task"
cat > "$out/change" <<EOF
(change $base
  (task $task)
  (set plan_write
    (contract
      (in (size u8) (sent u8) (count u8))
      (out (option u8))
      (require (le sent size))
      (ensure (eq result
        (if (le (sum sent count) size) (some (add sent count)) none)))))
  (set plan_write (body (call step size sent count))))
EOF
"$a" diff "$src" --task "$task" < "$out/change"
"$a" verify "$src" "$task" < "$out/change" > "$out/fixed.apace"
cmp "$out/fixed.apace" verification/fixtures/a.apace
```

With `--task`, `diff` checks write scope before comparing. A draft that misses a requested case can still get a complete report. The task check explains the mismatch and the command returns nonzero. Use `verify` to obtain the accepted draft.

The checker reports `established repair 32896 0 32896` on stderr. The task selected 32,896 existing inputs, added zero inputs and changed all 32,896 selected answers. A fix that misses just the empty write at the end of a six-byte buffer gets `For input (6, 6, 0), expected some(6) but got none.` Retry with the same version. Failed and unfinished checks return nonzero and print no draft. Verification never publishes an edit.

Use `replace` for existing inputs and `extend` for new ones. To also [handle invalid cursors](../../docs/change-examples.md#extending-the-domain), add this clause after `replace` inside the task.

```lisp
(extend plan_write (when (gt sent size)) (expect none))
```

The [combined fix](../../verification/fixtures/extended.apace) admits every input and rejects invalid cursors before calling the helper. Each case must select at least one input, make a difference and be disjoint from the others. The issuer names inputs using the original signature. The new contract must guarantee the requested answer and the implementation must return it. See the [checker limits and replay instructions](../../verification/readme.md#intentional-changes).

### Who controls the task

The issuer controls the task directory and the version passed to `propose` or `verify`. When accepting input from an agent, give it the focus and take only the proposed change from it. Keep the expected version, source and tool configuration under issuer control. Local commands rely on the caller for that separation. Anyone able to run `issue` can create a different task. Neither an arbitrary task version nor the output of `change` proves authorization.

Tasks default to `$APACE_AUTHOR_BUILD/tasks` or `apps/author/.build/tasks`. Set `APACE_TASK_DIR` to a private directory to keep them elsewhere. Each version names one file. Its first line records the resolved task, followed by any request supplied with `--request`. The version covers both. The tool never interprets the attached text as permission. Reissuing identical records returns the same version. Missing or modified records fail closed.

## Writing proposals

A proposal starts with `(change SNAPSHOT ...)` and contains one or more operations. Replacements and additions are resolved together. A rejected request returns a nonzero status and no draft.

- Use `(set TARGET PART)` to replace a complete `label`, `export`, `contract`, `body` or record `shape`. Use the original handles throughout a proposal, including when renaming a definition. A label change leaves existing calls and the export intact.
- Use `(add (fn NAME ...))` or `(add (type NAME ...))` to introduce a definition. Follow the [example draft](tests/flip.draft) for the remaining parts. New definitions can refer to each other, including forward references.
- In a new or replaced body, explicit bindings come first. An unbound call reuses the old body's alias if it had one. Otherwise the tool looks for a unique definition with that name. To change a call's target deliberately, supply a new `use`. Repeated calls share a binding.
- Use `$NAME` for record references in new or replaced parts. In a shell, quote the here-document delimiter or escape the dollar sign to prevent variable expansion. Saved source contains the actual IDs.

For an existing program, `format` and `canon` preserve the stored references. Use `init` only when the input intentionally relies on name resolution. A new program can start with a short draft. Subsequent edits should start with the saved source.

## What gets checked

The authoring tool checks the source structure and references it uses. A draft may still fail to compile. Run `check` for compiler C's grammar, type, entry and cycle checks. It neither runs the result nor proves that behavior was preserved. The separate [planner checker](../../verification/readme.md) covers the small [two-edit example](../../docs/graph-examples.md#two-edits-against-the-same-snapshot). That example uses a different entry point from C.

This version covers functions and record types in one `(apace 0)` stream. Packages, general specifications and acceptance policy are outside this command. Input including the request must fit 4 MiB, output must fit 4 MiB and the reader has room for 524,276 tokens including parentheses and request metadata. There are at most 1,024 definitions, 256 nested lists, 256 bindings per body and 32,768 bindings overall. Compiler C has its own [limits](../../compiler/c/readme.md#storage-and-dynamic-allocation).

## Development

Run `.build/test .build/c2 author` after building. It checks round trips through the compiler sources, runs a generated byte inverter, reproduces the planner proposals and exercises rejected edits. Run [the authoring workflows](../../verification/benchmark/readme.md#from-checkout-to-a-reviewed-draft) to measure complete edits and recovery from a failed preservation check.

The [Apace program](author.apace) reads and indexes expressions, resolves edits and call bindings, orders definitions, and renders source. The [expander](expand.apace) and [compact printer](compact.apace) handle quoted arrays. A second entry on the expander maps diagnostic positions back to the original file. The [native driver](driver.draft) handles files and snapshots. The [declaration pass](declarations.draft) and the package reader share a [form parser](forms.draft). It dispatches [reader requests](read.draft), [compilation](compile.draft), [diagnostics](diagnose.draft) and [task verification](tasks.draft) using the [shared command helpers](../cli.md). The build joins indented lines once to bootstrap the reader, then requires its own `canon` output to match. Keep the source in the tool's `format` layout.

The build also produces a smaller reader from the same source. The driver uses it only when the entire request fits 65,524 bytes. Each token consumes at least one byte. The full reader works on its own, including in packages that copy just `author`. Both variants reserve twelve token slots for lookahead and check the rendered byte count before writing output.
