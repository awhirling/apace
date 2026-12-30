#!/bin/sh
# Only assemble requests and compare exact responses. The tools and oracle run in Apace.
set -eu
umask 077
bin=${1:?supply the directory containing evaluate, check and oracle}
cases=verification/tests
plans=verification/fixtures
tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-checks.XXXXXXXX")
trap 'rm -f "$tmp/input" "$tmp/expected" "$tmp/actual"; rmdir "$tmp"' EXIT

expect() {
    program=$1
    line=$2
    shift 2
    printf '%s\n' "$line" > "$tmp/expected"
    cat "$@" > "$tmp/input"
    "$bin/$program" < "$tmp/input" > "$tmp/actual"
    if ! cmp -s "$tmp/expected" "$tmp/actual"; then
        printf 'Failed %s on %s\n' "$program" "$*" >&2
        diff -u "$tmp/expected" "$tmp/actual" >&2 || :
        exit 1
    fi
}

evaluate() {
    printf '%s\n' "$1" | expect evaluate "$2" - "$3"
}

for plan in base a b diamond; do
    snapshot="$plans/$plan.apace"
    evaluate '6 3 3' 'some 6' "$snapshot"
    evaluate '6 3 4' 'none' "$snapshot"
    evaluate '255 255 0' 'some 255' "$snapshot"
    evaluate '255 255 1' 'none' "$snapshot"
    evaluate '0 1 0' 'outside_domain' "$snapshot"
    printf '0\n' | expect oracle 'matched 16777216' - "$snapshot"
done
evaluate '6 3 4' 'fault call_require 6 3 4 482 316' "$plans/ab.apace"
printf '1\n' | expect oracle 'matched 16777216' - "$plans/ab.apace"
printf '0\n' | expect oracle 'matched 0' - "$cases/changed.apace"

base="$plans/base.apace"
expect check 'established 8421376 8421376' "$base"
expect check 'established exact 8421376 8421376' "$base" "$plans/a.apace"
expect check 'established exact 8421376 2829056' "$base" "$plans/b.apace"
expect check 'refuted call_require 0 0 1 476 310 5592320' "$plans/ab.apace"
expect check 'refuted call_require 0 0 1 1120 954 5592320' "$plans/a.apace" "$plans/ab.apace"
expect check 'refuted call_require 0 0 1 1116 950 5592320' "$plans/b.apace" "$plans/ab.apace"

# Domain, allowed set and actual answer are different obligations.
expect check 'established 8421376 8421376' "$cases/changed.apace"
expect check 'refuted result 0 0 0 865 0 32896' "$base" "$cases/changed.apace"
expect check 'refuted allowed 0 0 0 865 0 8421376' "$base" "$cases/weaker.apace"
expect check 'refuted domain 0 0 1 841 0 5592320' "$base" "$cases/restricted.apace"
expect check 'refuted empty_domain 14' "$cases/empty.apace"
expect check 'established exact 8421376 8421376' "$base" "$cases/arg-order.apace"

# A helper can fail on inputs its caller never sends.
evaluate '6 3 4' 'none' "$cases/hidden.apace"
expect check 'refuted ensure 0 0 1 537 0 5592320' "$cases/hidden.apace"
evaluate '0 0 0' 'fault ensure 0 0 0 190 0' "$cases/broken.apace"
expect check 'refuted ensure 0 0 0 184 0 32896' "$cases/broken.apace"
evaluate '0 1 1' 'fault underflow 0 1 1 170 0' "$cases/unsafe.apace"
expect check 'refuted underflow 0 1 0 845 0 8355840' "$base" "$cases/unsafe.apace"
evaluate '0 0 0' 'none' "$cases/skip.apace"
evaluate '6 3 4' 'fault overflow 6 3 4 217 0' "$cases/skip.apace"
expect check 'refuted overflow 1 0 0 211 0 16711680' "$cases/skip.apace"
evaluate '0 0 0' 'some 255' "$cases/complement.apace"
expect check 'established 16777216 0' "$cases/complement.apace"

# Even when the actual answer passes, the guarantee may fault on a hypothetical result.
evaluate '0 0 0' 'none' "$cases/partial.apace"
expect check 'unknown postcondition 174' "$cases/partial.apace"
evaluate '0 0 0' 'invalid expression 193' "$cases/invalid.apace"
expect check 'invalid expression 187' "$cases/invalid.apace"
expect check 'invalid declaration 1362' "$base" "$base" "$base"
printf '(apace 0' | expect check 'invalid input 8' -

# Only the explicitly supplied input cases can override exact preservation.
# There is one exact fit for each sent <= size. New inputs have sent > size
# and can take all 256 lengths. Together the cases cover 8,388,736 triples.
intent() {
    expected=$1
    rules=$2
    shift 2
    printf '(intent %s)\n' "$rules" | expect check "$expected" - "$@"
}
caller=@027378efb0544b6e8ab934f4ae56f098
helper=@5437a6b4c7da4297a4812cd11e503825
bug="$cases/changed.apace"
extended="$plans/extended.apace"
repair="(replace $caller (when (eq (sum sent count) size)) (expect (some size)))"
extend="(extend $caller (when (gt sent size)) (expect none))"
intent 'established intent 32896 0 32896' "$repair" "$bug"
intent 'established repair 32896 0 32896' "$repair" "$bug" "$plans/a.apace"
intent 'established repair 0 8355840 8355840' "$extend" "$base" "$extended"
intent 'established repair 32896 8355840 8388736' "$repair $extend" "$bug" "$extended"
evaluate '6 7 0' 'none' "$extended"
evaluate '6 6 0' 'some 6' "$extended"
intent 'refuted expected 0 0 0 93 0 256' "$repair" "$bug" "$bug"
intent 'refuted domain 0 1 0 929 0' "$extend" "$base" "$base"
intent 'refuted domain 0 1 0 963 0' "$repair" "$bug" "$extended"
intent 'refuted result 0 0 0 943 0' "$extend" "$bug" "$extended"
intent 'refuted allowed 0 0 0 973 0' "$repair" "$bug" "$cases/weaker.apace"
intent 'refuted call_require 0 0 1 1265 1099' "$repair" "$bug" "$plans/ab.apace"
intent 'refuted ensure 0 0 1 1326 0 5592320' "$repair" "$bug" "$cases/hidden.apace"
intent 'unknown postcondition 963' "$repair" "$bug" "$cases/partial.apace"

# A narrower promise alone can be the repair. A matching execution with
# the old unconstrained promise still fails.
promise="(replace $caller (when (le sent size)) (expect (if (le (sum sent count) size) (some (add sent count)) none)))"
intent 'established repair 8421376 0 8421376' "$promise" "$cases/weaker.apace" "$base"
intent 'refuted allowed 0 0 0 942 0' "$promise" "$cases/weaker.apace" "$cases/weaker.apace"

# The guard applies everywhere. Its outcome is evaluated only where selected.
intent 'refuted case_fault 0 1 0 67 0' "(replace $caller (when (gt count (sub size sent))) (expect none))" "$base"
intent 'refuted case_fault 1 1 255 87 0' "(replace $caller (when (eq sent size)) (expect (some (add sent count))))" "$base"
intent 'established repair 32896 0 32896' "(replace $caller (when (eq (sum sent count) size)) (expect (some (add sent count))))" "$bug" "$base"
intent 'refuted overlap 0 0 0 192 0' "$repair $repair" "$bug"
intent 'refuted empty_case 87' "$extend (replace $caller (when false) (expect none))" "$base"
intent 'refuted no_change 87' "$extend $repair" "$base"
intent 'refuted case_domain 0 1 0 71 0' "(replace $caller (when true) (expect none))" "$base"
intent 'refuted case_domain 0 0 0 70 0' "(extend $caller (when true) (expect none))" "$base"
intent 'invalid expression 57' "(replace $caller (when size) (expect none))" "$base"
intent 'invalid expression 71' "(replace $caller (when true) (expect result))" "$base"
intent 'invalid expression 71' "(replace $caller (when true) (expect (call step size sent count)))" "$base"
intent 'invalid intent 8' "(replace $helper (when true) (expect none))" "$base"
intent 'invalid intent 8' "(replace $caller (when true) (expect (some 1) none))" "$base"

# Intersect the comparison with changes in the selector and in the
# expected value. Check even the last point of the last interval.
last="(replace $caller (when (and (eq size 255) (and (eq sent 255) (eq count 255)))) (expect (some 0)))"
intent 'established intent 1 0 1' "$last" "$base"
intent 'refuted expected 255 255 255 121 0 256' "$last" "$base" "$base"
vary="(replace $caller (when (le sent size)) (expect (some count)))"
intent 'established intent 8421376 0 8388480' "$vary" "$base"
intent 'refuted expected 0 0 1 81 1 256' "$vary" "$base" "$base"
sh verification/tests/diff.sh "$bin"
sh verification/tests/incremental.sh "$bin"
sh verification/tests/graph.sh "$bin"
sh verification/tests/calls.sh "$bin"
printf 'All checks passed.\n'
