# Working with Apace

Apace is pre-alpha and has no users. Backward compatibility with older builds is unnecessary. Prefer the simplest design for the current project. When changing an API, file format, or workflow, update the callers, tests, and documentation together. Skip legacy code paths, compatibility shims, and migrations unless explicitly requested. Preserve existing data and work.

Prefer [`apace-author`](apps/author/readme.md) for reading and editing Apace. Run it from the repository root. Pass a file or [a directory](apps/author/readme.md#edit-a-split-program) whose top-level `*.apace` files form one program.

For a command's **`.draft` sources**, run `apps/author/apace-author targets PATH.draft` to find every build target that includes the file. Use [`--target NAME`](apps/author/readme.md#edit-a-build-target) in place of FILE. For example, `apps/author/apace-author focus --target apace-author problem --expression let:written`. The author assembles the inputs, resolves names and uses the build's IDs. For sources outside the manifests, follow the component's build instructions.

If the native tool is missing, [build the tools](readme.md#build-the-tools) and run `.build/build-author PATH_TO_COMPILER_C` with [C2](compiler/c/readme.md) for Apple silicon or Linux x86-64. Rebuild after changing the tool itself, then run `.build/test .build/c2 author`.

## Edit an existing program

Use `list` to find a definition and `focus` to read its contract, body, direct dependencies' contracts and relevant record shapes. Use the full `@ID` if a label is ambiguous. Keep the snapshot from the focus you actually reviewed.

- Use `focus FILE NAME --expression let:VAR` for a bound value or `--expression call:HELPER` for a call. The same selectors work for `--outline` and `replace FILE NAME PATH SNAPSHOT`. For repeated names, inspect the numeric paths. Use [`let*`](apps/author/select.md#write-a-sequence-of-bindings) for sequential bindings in drafts, changes and replacements.
- Use `focus FILE FIRST SECOND --shared` for related definitions, or `--contract` or `--body` for specific parts. Append `--limit 2048` to cap output in bytes. Review omitted code with a more specific selection before editing.
- For a directory or build target, append `--out NEW_DIR` to `change` or `replace`. For additions pass `--into NAME.apace` for a directory or `--into PATH.draft` for a target. Review the checked files before applying edits. Target output mirrors checkout paths. Check other affected targets after changing shared files.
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
read -r tag base rest < "$tmp/focus"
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
- `check` compiles with C. Run the relevant behavior tests separately. The [planner fixtures](verification/readme.md) use their own evaluator and checker.

## Create definitions

For a new program, follow [flip.draft](apps/author/tests/flip.draft). Run `apps/author/apace-author init FILE` once and save its output as the baseline. Reinitializing the unnamed draft generates different IDs. To extend an existing program, use `(add (fn NAME ...))` or `(add (type NAME ...))` inside `change`.

Write `(call NAME ...)` to infer a binding. Existing local aliases take precedence over matching labels. Use `(use ALIAS TARGET)` to bind a call explicitly. Refer to record types as `$NAME` in drafts and proposals. Escape the dollar sign in an unquoted shell here-document.
