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

for plan in base a b; do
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
printf 'All checks passed.\n'
