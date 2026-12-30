#!/bin/sh
# A behavioral report counts differences. It grants no write permission.
set -eu
export LC_ALL=C
bin=$1
plans=verification/fixtures
tests=verification/tests
base=$plans/base.apace
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
compare() {
    { printf '\001'; cat "$1"; printf '\000'; cat "$2"; } > "$tmp/input"
    "$bin/check" < "$tmp/input" > "$tmp/rows"
}
expect() {
    grep -Fxq "$1" "$tmp/rows" || { cat "$tmp/rows" >&2; exit 1; }
}
diagnostic() {
    compare "$1" "$2"
    test "$(wc -l < "$tmp/rows")" -eq 1
    grep -Eq "^$3 " "$tmp/rows" || { cat "$tmp/rows" >&2; exit 1; }
}

# The two permission changes and the return change occupy the same set.
compare "$tests/changed.apace" "$plans/a.apace"
diff -u - "$tmp/rows" <<'ROWS'
diff 16777216 8421376 8421376 8421376 32896 1 1
export 14 75 102 112 122
gained 0 0 0 257 257 0 0 257 1
lost 0 0 0 257 257 0 0 257 1
added 32896 2 0 256 0 1 18 0 1
removed 32896 2 0 256 0 1 18 256 1
returned 32896 2 0 256 0 1 18 257 1
end
ROWS
compare "$base" "$tests/changed.apace"
expect 'returned 32896 2 0 0 256 18 1 257 1'

# Domain changes do not also count as changed answers or permissions.
compare "$base" "$plans/extended.apace"
expect 'diff 16777216 8421376 16777216 8421376 8355840 1 1'
expect 'gained 8355840 8 256 257 256 0 1 257 1'
expect 'added 0 0 0 257 257 0 0 257 1'
expect 'returned 0 0 0 257 257 0 0 257 1'
compare "$base" "$tests/restricted.apace"
expect 'lost 5592320 4 1 256 257 1 0 257 1'

# A weaker contract permits another 256 results for every admitted triple.
compare "$base" "$tests/weaker.apace"
expect 'diff 16777216 8421376 8421376 8421376 8421376 1 2'
expect 'added 8421376 7 0 0 0 0 0 256 256'
expect 'returned 0 0 0 257 257 0 0 257 1'
compare "$tests/weaker.apace" "$base"
expect 'removed 8421376 7 0 0 0 0 0 256 256'
compare "$tests/open.apace" "$tests/open-none.apace"
expect 'diff 16777216 8421376 8421376 8421376 2829056 2 2'
expect 'returned 2829056 3 0 0 256 16 1 257 1'

# Two affine answers coincide exactly once per row. Neither a sample nor
# the first interval describes the entire set.
program() {
    cat <<PROGRAM
(apace 0)
(fn @027378efb0544b6e8ab934f4ae56f098 (label example) (export example)
  (contract (in (x u8) (y u8) (z u8)) (out (option u8))
    (require $1) (ensure $2)) (body $3))
PROGRAM
}
program true true '(some z)' > "$tmp/byte"
program true true '(some 7)' > "$tmp/seven"
compare "$tmp/byte" "$tmp/seven"
expect 'diff 16777216 16777216 16777216 16777216 16711680 2 2'
expect 'returned 16711680 0 0 0 7 8 0 257 1'
program true '(eq result none)' none > "$tmp/closed"
compare "$tmp/closed" "$tmp/byte"
expect 'diff 16777216 16777216 16777216 16777216 16777216 1 2'
expect 'added 16777216 15 0 256 0 1 8 0 256'
program false true none > "$tmp/empty"
diagnostic "$tmp/byte" "$tmp/empty" 'refuted empty_domain'

# Collect direct and indirect callers in both snapshots, once per side.
sed '3s/(add sent count)/(add count sent)/g' "$plans/diamond.apace" > "$tmp/commuted"
compare "$plans/diamond.apace" "$tmp/commuted"
expect 'diff 16777216 8421376 8421376 8421376 0 1 1'
test "$(grep -c '^caller 0 ' "$tmp/rows")" = 3
test "$(grep -c '^caller 1 ' "$tmp/rows")" = 3
compare "$base" "$base"
test "$(wc -l < "$tmp/rows")" -eq 8

# Exhaustion preserves positive witnesses but cannot certify a predicate.
awk 'NR == 2 {
    e = "(le sent size)"
    for (i = 0; i < 200; i++) e = "(not " e ")"
    sub(/\(le sent size\)/, e)
} {print}' "$tests/changed.apace" > "$tmp/costly"
compare "$base" "$tmp/costly"
awk '
    $1 == "diff" && $2 > 0 && $2 < 16777216 && $6 > 0 { n = $6 }
    $1 == "returned" && n && $2 == n && !$3 && !$7 && !$8 { ok = 1 }
    END { exit !ok }
' "$tmp/rows"

# Faults are not answers. A pair must contain two independent programs.
diagnostic "$base" "$plans/ab.apace" 'refuted call_require 0 0 1'
diagnostic "$plans/ab.apace" "$base" 'refuted baseline 0 0 1'
diagnostic "$base" "$tests/hidden.apace" 'refuted ensure'
diagnostic "$base" "$tests/partial.apace" 'unknown postcondition'
sed 's/(export plan_write)/(export another)/' "$base" > "$tmp/renamed"
diagnostic "$base" "$tmp/renamed" 'interface'
sed 's/@0273/@1273/g' "$base" > "$tmp/replaced"
diagnostic "$base" "$tmp/replaced" 'interface'
cat "$base" "$base" > "$tmp/two"
diagnostic "$tmp/two" "$base" 'invalid declaration'
diagnostic "$base" "$tmp/two" 'invalid declaration'
head -n 2 "$base" > "$tmp/head"
{ tail -n 1 "$base"; cat "$base"; } > "$tmp/splice"
diagnostic "$tmp/head" "$tmp/splice" 'invalid declaration'
{ cat "$base"; printf '\000'; } > "$tmp/nul"
diagnostic "$tmp/nul" "$base" 'invalid'
diagnostic "$base" "$tmp/nul" 'invalid'
printf '%32768s' ' ' > "$tmp/long"
diagnostic "$base" "$tmp/long" 'unknown token_limit'
echo "Behavioral diffs passed."
