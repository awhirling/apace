# Focus on one expression

Use a path to inspect and replace a small part of a function. The path belongs to a particular snapshot. Read it again if the source changes.

```sh
set -eu
a=apps/author/apace-author
src=apps/author/author.apace
tmp=$(mktemp -d)
"$a" focus "$src" digit --outline
"$a" focus "$src" digit --expression 0.0 > "$tmp/lower"
cat "$tmp/lower"
read -r tag base rest < "$tmp/lower"
echo '(gt ch 47)' | "$a" replace "$src" digit 0.0 "$base" > "$tmp/draft"
"$a" check "$tmp/draft"
"$a" focus "$tmp/draft" digit --body
```

The outline shows `(0 and 2)`, `(0.0 le 2)` and `(0.1 le 2)`. Each row gives a path, the operator or value, and the operand count for lists. The edit replaces `(le 48 ch)` while keeping the upper bound and the function's contract.

- `0` selects the body expression after any `use` bindings. Append `.0` for the first operand, `.1` for the second, and so on. For `(call flip input)`, the alias is `0.0` and the argument is `0.1`. Quoted byte arrays are single leaves.
- `--outline PATH` lists the next level. `--expression PATH` prints the whole selected expression.
- `replace` reads exactly one expression from stdin. It preserves local bindings and uses the same call resolution and snapshot checks as `change`. With a file, it prints a canonical draft for you to review and check. With a [directory](readme.md#edit-a-split-program), append `--out NEW_DIR` to write a checked source tree.

## Select by name

Use `let:NAME` for the value assigned by a `let` or `call:NAME` for a whole call. A call can be selected by its local alias or the label shown in its `use` binding. These selectors search only the body expression. They work with `--outline`, `--expression` and `replace`.

```sh
set -eu
a=apps/author/apace-author
src=docs/fixtures/reverse.apace
tmp=$(mktemp -d)
"$a" focus "$src" reverse_input --expression call:exchange > "$tmp/view"
cat "$tmp/view"
read -r tag base rest < "$tmp/view"
echo '(call flip input)' |
  "$a" replace "$src" reverse_input call:exchange "$base" > "$tmp/draft"
```

Here `call:exchange` and `call:flip` both find `(call flip input)`. The view gives its numeric path, `0.1.0.1`. If a selector matches more than once, the tool reports two candidate paths. Read the intended occurrence by numeric path before replacing it.

## Write a sequence of bindings

`(let* ((NAME VALUE) ...) RESULT)` lets each value use earlier names. Use it in drafts, changes and replacement expressions, including nested expressions. The author expands this shorthand into ordinary nested `let` expressions for the compiler.

```sh
set -eu
a=apps/author/apace-author
src=docs/fixtures/reverse.apace
tmp=$(mktemp -d)
"$a" focus "$src" exchange --body > "$tmp/view"
cat "$tmp/view"
read -r tag base rest < "$tmp/view"
"$a" replace "$src" exchange 0 "$base" > "$tmp/draft" <<'EOF'
(let* ((saved (at src 0))
       (right (put src 1 saved)))
  (put right 0 (at src 1)))
EOF
"$a" check "$tmp/draft"
"$a" focus "$tmp/draft" exchange --expression let:right
```

## Compare definitions

```sh
a=apps/author/apace-author
src=docs/fixtures/reverse.apace
"$a" focus "$src" exchange reverse_input --shared
"$a" focus "$src" exchange reverse_input --contract
"$a" focus "$src" reverse_input --body
```

`--shared` shows requested definitions together, followed by one copy of each remaining dependency's contract or record shape. `--contract` shows just the requested contracts or shapes. `--body` shows just the requested function bodies and their bindings. Use the full `@ID` for ambiguous labels. Keep using ordinary `focus FILE TARGET TASK` to see a task's permissions.

## Limit a view

Append `--limit BYTES` to ordinary focus or a selection above, for example `apace-author focus FILE NAME --body --limit 2048`. The budget can be 128 to 4194304 bytes and includes the snapshot and final newline. A view that fits stays unchanged. A longer view ends at a complete heading, clause or outline row. An `(omitted N)` marker gives the number of bytes left out. Use a narrower selection or raise the limit to review omitted content before editing.
