# apace-author

Write a new program with short names, inspect one function and its dependencies, or propose a change against a saved file. The tool reads one complete program at a time. It prints results to stdout and leaves the input file alone. Redirect drafts to **a different file**.

## Build

From the repository root, use the native compiler for your host. On [Apple silicon](../../compiler/macos/readme.md#rebuild-from-linux-b2) run `apps/author/build.sh "$work/mac0"`. On [Linux x86-64](../../compiler/readme.md#rebuild-from-source) run `apps/author/build.sh "$b/b2"`. This places the tool and a copy of that compiler in the ignored `apps/author/.build` directory. Set `APACE_AUTHOR_BUILD` to an absolute directory for both build and use to keep them elsewhere.

## Try an edit

The [example](tests/flip.draft) inverts one byte. It uses `(fn invert ...)` to declare a helper, `(call invert entry)` to call it, and `$cell` to refer to a record type. Start by assigning permanent IDs. Save this output as the baseline. Initializing the same unnamed draft a second time creates different identities.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
"$a" init apps/author/tests/flip.draft > "$out/flip.apace"
"$a" check "$out/flip.apace"
"$a" focus "$out/flip.apace" invert > "$out/focus"
cat "$out/focus"
```

The first line contains a snapshot handle. Keep it with the context you read. Replace the helper body with an equivalent expression using exclusive OR. The existing contract and ID carry over.

```sh
base=$(awk 'NR == 1 { print $2 }' "$out/focus")
"$a" change "$out/flip.apace" > "$out/draft.apace" <<EOF
(change $base
  (set invert
    (body (bxor (field entry value) 255))))
EOF
"$a" check "$out/draft.apace"
"$a" format "$out/draft.apace"
```

If the original file has changed, even just its whitespace, the proposal fails. Read the new focus and reconsider the edit. This first version compares the exact file bytes. It does not merge concurrent edits or publish a result.

## Commands

| Command | Result |
|---|---|
| `init FILE` | Assign fresh IDs where omitted, resolve named references and print canonical source. Existing IDs stay intact. |
| `list FILE` | Show the snapshot and every definition's kind, label and ID. |
| `focus FILE TARGET` | Show one definition with the contracts of its direct dependencies and relevant record shapes. Other function bodies stay out of context. |
| `change FILE` | Read one proposal from stdin and print the whole canonical draft. Reject stale handles, duplicate writes and unresolved references. |
| `format FILE` | Print indented source. |
| `canon FILE` | Print the single ID-sorted stream that compiler B reads. |
| `check FILE` | Compile that stream with B, discard the product and report any error against the original source. |

Use `-` for stdin except with `change`. A target can be a unique label or a full `@ID`. When two definitions share a label, use `list` to find the right ID. The name after `use` is local to that body. For example, `(use flip exchange)` binds `(call flip input)` to the definition whose handle is `exchange`.

## Writing proposals

A proposal starts with `(change SNAPSHOT ...)` and contains one or more operations. Replacements and additions are resolved together. A rejected request returns a nonzero status and no draft.

- Use `(set TARGET PART)` to replace a complete `label`, `export`, `contract`, `body` or record `shape`. Use the original handles throughout a proposal, including when renaming a definition. A label change leaves existing calls and the export intact.
- Use `(add (fn NAME ...))` or `(add (type NAME ...))` to introduce a definition. Follow the [example draft](tests/flip.draft) for the remaining parts. New definitions can refer to each other, including forward references.
- In a new or replaced body, explicit bindings come first. An unbound call reuses the old body's alias if it had one. Otherwise the tool looks for a unique definition with that name. To change a call's target deliberately, supply a new `use`. Repeated calls share a binding.
- Use `$NAME` for record references in new or replaced parts. In a shell, quote the here-document delimiter or escape the dollar sign to prevent variable expansion. Saved source contains the actual IDs.

For an existing program, `format` and `canon` preserve the stored references. Use `init` only when the input intentionally relies on name resolution. A new program can start with a short draft. Subsequent edits should start with the saved source.

## What gets checked

The authoring tool checks the source structure and references it uses. A draft may still fail to compile. Run `check` for compiler B's grammar, type, entry and cycle checks. It neither runs the result nor proves that behavior was preserved. The separate [planner checker](../../verification/readme.md) covers the small [two-edit example](../../docs/graph-examples.md#two-edits-against-the-same-snapshot). That example uses a different entry point from B.

This version covers functions and record types in one `(apace 0)` stream. Packages, general specifications, task permissions and acceptance policy are outside this command. Input including the request must fit 4 MiB, output must fit 4 MiB and the reader has room for 131,060 tokens including parentheses and request metadata. There are at most 1,024 definitions, 256 nested lists, 256 bindings per body and 32,768 bindings overall. Compiler B has its own [limits](../../compiler/readme.md#compiling-a-program).

## Development

Run `apps/author/tests/run.sh` after building. It checks round trips through the compiler sources, runs a generated byte inverter, reproduces the planner proposals and exercises rejected edits.

The [Apace program](author.apace) reads and indexes expressions, resolves edits and call bindings, orders definitions, and renders source. The [shell driver](apace-author) handles files, snapshot and ID generation, compiler invocation and displaying diagnostics. The build joins indented lines once to bootstrap the reader, then requires its own `canon` output to match. Keep the source in the tool's `format` layout.
