# Working with Apace

Apace is pre-alpha and has no users. Backward compatibility with older builds is unnecessary. Prefer the simplest design for the current project. When changing an API, file format, or workflow, update the callers, tests, and documentation together. Skip legacy code paths, compatibility shims, and migrations unless explicitly requested. Preserve existing data and work.

Prefer [`apace-author`](apps/author/readme.md) for reading and editing Apace. Run it from the repository root. Pass a file or [a directory](apps/author/readme.md#edit-a-split-program) whose top-level `*.apace` files form one program. For projects with generated definitions or multiple targets, use the component's build instructions.

If the native tool is missing, run `apps/author/build.sh PATH_TO_COMPILER_B` with the local [Apple silicon compiler](compiler/macos/readme.md) or [Linux x86-64 compiler](compiler/readme.md). Rebuild after changing the tool itself, then run `apps/author/tests/run.sh`.

## Edit an existing program

Use `list` to find a definition and `focus` to read its contract, body, direct dependencies' contracts and relevant record shapes. Use the full `@ID` if a label is ambiguous. Keep the snapshot from the focus you actually reviewed.

- Use `focus FILE NAME --outline` to navigate a large body. Read the selected expression with `--expression PATH`, then pipe its replacement to `replace FILE NAME PATH SNAPSHOT`. Use [`let*`](apps/author/select.md#write-a-sequence-of-bindings) at the root of a replacement for sequential bindings.
- Use `focus FILE FIRST SECOND --shared` for related definitions, or `--contract` or `--body` for specific parts.
- For a directory, append `--out NEW_DIR` to `change` or `replace`. For additions, also pass `--into NAME.apace`. Review the checked source files in the new directory before applying edits.
- For [concurrent assignments](verification/accord/readme.md#share-a-base-revision), keep the Accord store, project, base revision and issued task together. Rebase prepares a candidate. Checkpoint separately.

This example refactors the reversal helper in a temporary draft. **Always redirect to a different file.** The shell truncates a redirect destination before the tool reads its input.

```sh
set -eu
a=apps/author/apace-author
tmp=$(mktemp -d)
src=docs/fixtures/reverse.apace
"$a" list "$src"
"$a" focus "$src" exchange > "$tmp/focus"
cat "$tmp/focus"
base=$(awk 'NR == 1 { print $2 }' "$tmp/focus")
"$a" change "$src" > "$tmp/draft.apace" <<EOF
(change $base
  (set exchange
    (body
      (let left (at src 0)
        (put (put src 0 (at src 1)) 1 left)))))
EOF
"$a" check "$tmp/draft.apace"
"$a" format "$tmp/draft.apace"
```

- Replace only the parts needed for the task. Each `set` supplies a complete `body`, `contract`, `label`, `export` or record `shape`. Group related edits and additions in one `change`.
- Preserve existing IDs. Use the original names throughout a proposal, even when renaming. If the snapshot is stale, read the new focus and reconsider the edit before retrying.
- Review the draft against the current source before applying it. `change` prints a canonical draft. Use `format` for readable files such as `apps/author/author.apace` and `canon` for compiler input. Preserve the file's existing style.
- `check` compiles with B. Run the relevant behavior tests separately. The [planner fixtures](verification/readme.md) use their own evaluator and checker.

## Create definitions

For a new program, follow [flip.draft](apps/author/tests/flip.draft). Run `apps/author/apace-author init FILE` once and save its output as the baseline. Reinitializing the unnamed draft generates different IDs. To extend an existing program, use `(add (fn NAME ...))` or `(add (type NAME ...))` inside `change`.

Write `(call NAME ...)` to infer a binding. Existing local aliases take precedence over matching labels. Use `(use ALIAS TARGET)` to bind a call explicitly. Refer to record types as `$NAME` in drafts and proposals. Escape the dollar sign in an unquoted shell here-document.
