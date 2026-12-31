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
base=$(awk 'NR==1 {print $2}' "$tmp/lower")
echo '(gt ch 47)' | "$a" replace "$src" digit 0.0 "$base" > "$tmp/draft"
"$a" check "$tmp/draft"
"$a" focus "$tmp/draft" digit --body
```

The outline shows `(0 and 2)`, `(0.0 le 2)` and `(0.1 le 2)`. Each row gives a path, the operator or value, and the operand count for lists. The edit replaces `(le 48 ch)` while keeping the upper bound and the function's contract.

- `0` selects the body expression after any `use` bindings. Append `.0` for the first operand, `.1` for the second, and so on. For `(call flip input)`, the alias is `0.0` and the argument is `0.1`. Quoted byte arrays are single leaves.
- `--outline PATH` lists the next level. `--expression PATH` prints the whole selected expression.
- `replace` reads exactly one expression from stdin. It preserves local bindings and uses the same call resolution and snapshot checks as `change`. With a file, it prints a canonical draft for you to review and check. With a [directory](readme.md#edit-a-split-program), append `--out NEW_DIR` to write a checked source tree.

## Write a sequence of bindings

At the root of a replacement, `(let* ((NAME VALUE) ...) RESULT)` lets each value use earlier names. The author expands this shorthand into ordinary nested `let` expressions. The saved source and compiler use the usual Apace syntax.

```sh
set -eu
a=apps/author/apace-author
src=docs/fixtures/reverse.apace
tmp=$(mktemp -d)
"$a" focus "$src" exchange --body > "$tmp/view"
cat "$tmp/view"
base=$(awk 'NR==1 {print $2}' "$tmp/view")
"$a" replace "$src" exchange 0 "$base" > "$tmp/draft" <<'EOF'
(let* ((saved (at src 0))
       (right (put src 1 saved)))
  (put right 0 (at src 1)))
EOF
"$a" check "$tmp/draft"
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
