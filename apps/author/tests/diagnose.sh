#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
a=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/author-diagnostics.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

reject() {
    status=0
    "$a" "$@" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1 && test ! -s "$work/out" || { cat "$work/err" >&2; exit 1; }
}
expect() {
    grep -Fq -- "$1" "$work/err" || { cat "$work/err" >&2; exit 1; }
}

# Check every binding in the original source, even after a quoted byte
# expansion. The escaped quote does not expose 'issue' as a binding.
cat > "$work/names" <<'EOF'
(apace 0)
(fn @00000000000000000000000000000002
  (label same)
  (export run)
  (contract (in (src (array u8 1)) (resume u32))
    (out (pair u8 (pair (array u8 1) u32)))
    (require true) (ensure true))
  (body
    (let div (bytes 32 "\"(let issue 1 2)") (let done 0
      (pair 0 (pair src (u32 1)))))))
EOF
reject check "$work/names"
expect ':3:10: "same" is reserved.'
expect ':5:37: "resume" is reserved.'
expect ':9:50: "done" is reserved.'
test "$(grep -c 'is reserved' "$work/err")" = 3
sed 's/same/entry/;s/resume/n/;s/let done/let shl/' "$work/names" | "$a" check - > /dev/null

# A reserved parameter name must not change the role of the type that follows.
sed 's/same/entry/;s/resume/let/;s/let done/let shl/;s/(src (array/(loop (array/' "$work/names" |
    reject check -
expect '"loop" is reserved.'
expect '"let" is reserved.'
test "$(grep -c 'is reserved' "$work/err")" = 2

# Refine the primary literal diagnostic without losing later names.
sed 's/same/entry/;s/resume/n/;s/(let div /(let div (u8 300) (let x /; $s/$/)/' "$work/names" |
    reject check -
expect ':9:18: A u8 literal cannot exceed 255.'
expect '"done" is reserved.'

# Only the state and cursor introduce names in a loop. The two some
# patterns bind names, while the some constructor introduces none.
sed 's/(sum_bytes 0)/(all 0)/;s/(i (range 3))/(done (range 3))/;s/(some n)/(some same)/g' \
    compiler/fixtures/options.apace | reject check -
expect '"all" is reserved.'
expect '"done" is reserved.'
test "$(grep -c '"same" is reserved' "$work/err")" = 2
test "$(grep -c 'is reserved' "$work/err")" = 4

# A missing close after a named edit should point past the final token,
# even if only the outer change remains open. Ignore quoted parentheses.
src=docs/fixtures/reverse.apace
rev=$("$a" list "$src" | awk 'NR == 1 {print $2}')
reject change "$src" <<EOF
(change $rev
  (set exchange
    (body (bytes 32 "((\"()")))
EOF
expect 'change:3:32: Unmatched parenthesis.'
expect "Missing ')'."
expect "'set exchange'"
reject change "$src" <<EOF
(change $rev
  (set exchange (body src)
  (set reverse_input (label run)))
EOF
expect "Close 'set exchange' before this edit."
printf '(change %s\n(set exchange (body (let x 0 x)\n' "$rev" | reject change "$src"
expect "Missing 3 closing parentheses."
expect "'body' opened at 2:15."
printf '(apace 0)\n)' | reject format -
expect "-:2:1: Unmatched parenthesis. Unexpected ')'."
echo 'Reserved names, literal hints and unmatched parentheses passed.'
