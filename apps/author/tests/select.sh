#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
a=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/author-select.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
reject() {
    reason=$1
    shift
    if "$a" "$@" > "$work/bad" 2> "$work/error" || [ -s "$work/bad" ] ||
        ! grep -Fq "$reason" "$work/error"; then
        echo "Expected rejection containing '$reason' from $*" >&2
        cat "$work/error" >&2
        exit 1
    fi
}
src=docs/fixtures/reverse.apace
"$a" focus "$src" reverse_input --body > "$work/body"
grep -Fq '(use flip exchange)' "$work/body"
if grep -Eq '\(contract|\(fn exchange' "$work/body"; then exit 1; fi
snapshot=$(awk 'NR==1 {print $2}' "$work/body")
"$a" focus - reverse_input exchange --contract < "$src" > "$work/contracts"
test "$(grep -c '(contract' "$work/contracts")" = 2
if grep -Fq '(body' "$work/contracts"; then exit 1; fi
grep -Fq "(focus $snapshot" "$work/contracts"
"$a" focus "$src" reverse_input --shared > "$work/one"
"$a" focus "$src" reverse_input > "$work/plain"
cmp "$work/one" "$work/plain"
"$a" focus "$src" exchange --outline > "$work/tree"
grep -Fq '(0.0 put 3)' "$work/tree"
if grep -Fq '0.0.2' "$work/tree"; then exit 1; fi
"$a" focus "$src" exchange --outline 0.0 | grep -Fq '(0.0.2 at 2)'
"$a" focus "$src" exchange --expression 0.0.2 | grep -Fq '(expression 0.0.2 (at src 1))'
"$a" focus "$src" reverse_input --expression 0.1.0.1 | grep -Fq '(call flip input)'

# Select a dependency explicitly, then request it again by ID. Preserve one
# complete definition for each target and one copy of the shared record.
"$a" init apps/author/tests/flip.draft > "$work/flip"
invert=$(awk '$4=="invert)" {print $2}' "$work/flip")
"$a" focus "$work/flip" main invert "$invert" --shared > "$work/shared"
test "$(grep -c '(fn invert' "$work/shared")" = 1
test "$(grep -c '(type cell' "$work/shared")" = 1
test "$(grep -c '(body' "$work/shared")" = 2
"$a" focus "$work/flip" cell --contract | grep -Fq '(shape (record (value u8)))'
reject 'No body' focus "$work/flip" cell --body
reject 'Unknown definition' focus "$work/flip" invert missing --shared
# A field named bytes is still navigable.
sed 's/value/bytes/g' apps/author/tests/flip.draft | "$a" init - > "$work/field"
"$a" focus "$work/field" main --expression 0.1.1.0 | grep -Fq '(at data 0)'

# Replacing an operand keeps both the local alias and an unused alias.
sed 's/(use flip \([^)]*\))/(use spare \1) (use flip \1)/' "$src" > "$work/with aliases"
rev=$("$a" focus "$work/with aliases" reverse_input --body | awk 'NR==1 {print $2}')
printf '%s\n' '(call flip' '  (call flip input))' |
    "$a" replace "$work/with aliases" reverse_input 0.1.0.1 "$rev" > "$work/changed"
sed 's/(call flip input)/(call flip (call flip input))/' "$work/with aliases" > "$work/expected"
cmp "$work/expected" "$work/changed"
"$a" check "$work/changed" > /dev/null
printf '%s' 1 | "$a" replace "$src" exchange 0.0.2.1 "$snapshot" > "$work/no-op"
cmp "$src" "$work/no-op"
echo '(call exchange input)' | "$a" replace "$src" reverse_input 0.1.0.1 "$snapshot" > "$work/inferred"
grep -Fq '(use exchange @10c2a6fd09ac47038126bd6856af5c77)' "$work/inferred"

# The second binding can read the first. Only ordinary Apace reaches B.
"$a" replace "$src" exchange 0 "$snapshot" > "$work/chain" <<'EOF'
(let* ((saved (at src 0))
       (right (put src 1 saved)))
  (put right 0 (at src 1)))
EOF
grep -Fq '(body (let saved (at src 0) (let right (put src 1 saved) (put right 0 (at src 1)))))' "$work/chain"
"$a" check "$work/chain" > /dev/null
echo '(let* ((bad src src)) bad)' | reject 'binding 1' replace "$src" exchange 0 "$snapshot"
echo '(let* ((x src)) x x)' | reject 'Expected (let*' replace "$src" exchange 0 "$snapshot"
printf '(let* ((x src)\n       (y x\n' | reject 'expression:2:8:' replace "$src" exchange 0 "$snapshot"

# Duplicate labels must remain distinct when matching targets and dependencies.
sed 's/(label exchange)/(label reverse_input)/' "$src" > "$work/duplicate"
left=$(awk 'NR==2{print $2}' "$src")
right=$(awk 'NR==3{print $2}' "$src")
reject 'Ambiguous label' focus "$work/duplicate" reverse_input --outline
"$a" focus "$work/duplicate" "$right" "$left" --shared > "$work/shared"
grep -Fq "(use flip $left)" "$work/shared"
test "$(grep -c '(body' "$work/shared")" = 2
rev=$(awk 'NR==1 {print $2}' "$work/shared")
echo '(call flip input)' | "$a" replace "$work/duplicate" "$right" 0.1.0.1 "$rev" > "$work/no-op"
cmp "$work/duplicate" "$work/no-op"

# The string is a single leaf. Its quotes and parentheses cannot end the edit.
"$a" change "$src" > "$work/expanded" <<END
(change $snapshot (set exchange (body (bytes 2 ")("))))
END
"$a" compact "$work/expanded" > "$work/quoted"
"$a" focus "$work/quoted" exchange --expression 0 > "$work/literal"
grep -Fq '(bytes 2 ")(")' "$work/literal"
rev=$(awk 'NR==1 {print $2}' "$work/literal")
reject 'No expression' focus "$work/quoted" exchange --expression 0.0
printf '%s\n' '(bytes 2 "\")")' | "$a" replace "$work/quoted" exchange 0 "$rev" > "$work/escaped"
grep -Fq '(put (put (fill u8 2 0) 0 34) 1 41)' "$work/escaped"

cat "$src" > "$work/stale"
printf '\n' >> "$work/stale"
echo src | reject 'Stale snapshot' replace "$work/stale" exchange 0 "$snapshot"
echo src | reject 'No expression' replace "$src" exchange 0.9 "$snapshot"
reject 'Use path' focus "$src" exchange --expression 0.01
reject 'Supply one expression' replace "$src" exchange 0 "$snapshot" </dev/null
echo 'src src' | reject 'Supply one expression' replace "$src" exchange 0 "$snapshot"
echo '(at src 0' | reject 'Unmatched parenthesis' replace "$src" exchange 0 "$snapshot"
echo 'src)) (set reverse_input (label renamed)' |
    reject 'Unexpected closing' replace "$src" exchange 0 "$snapshot"
echo '(bytes 2 ")(") (set reverse_input (label renamed))' |
    reject 'Supply one expression' replace "$src" exchange 0 "$snapshot"
echo '(bytes 2 "open)' | reject 'Unclosed string' replace "$src" exchange 0 "$snapshot"
printf 'src\000junk' | reject 'Invalid byte' replace "$src" exchange 0 "$snapshot"
echo 'Selective focus, shared dependencies and expression edits passed.'
