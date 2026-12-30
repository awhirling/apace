#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/scalar-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
author=apps/author/apace-author
cases=verification/scalar/tests/cases.apace
inspect=apps/inspect/inspect.apace
digit=apps/author/author.apace
base=$work/base
draft=$work/draft
report=$work/report

has() {
    if ! grep -Fq "$1" "$report"; then
        printf 'Missing %s in this report\n' "$1" >&2
        cat "$report" >&2
        exit 1
    fi
}
run() {
    expected=$1
    shift
    rc=0
    "$author" scalar "$@" --json > "$report" 2> "$work/error" || rc=$?
    if [ "$rc" != "$expected" ] || [ "$(wc -l < "$report")" -ne 1 ]; then
        printf 'Unexpected result for %s\n' "$*" >&2
        cat "$report" "$work/error" >&2
        exit 1
    fi
}
established() {
    run 0 "$@"
    has '"status":"established"'
}
reject() {
    status=$1
    reason=$2
    shift 2
    run 1 "$@"
    has "\"status\":\"$status\""
    has "\"reason\":\"$reason\""
}
# A second function in a complete B program. Unused definitions are checked too.
subject() {
    cat docs/fixtures/reverse.apace > "$1"
    printf '(fn @331220a937923568715eb421003d7bca (label test) (export) (contract (in %s) (out %s) (require %s) (ensure %s)) (body %s))\n' \
        "$2" "$3" "$4" "$5" "$6" >> "$1"
}

"$author" format verification/scalar/checker.apace > "$work/formatted"
cmp verification/scalar/checker.apace "$work/formatted"
established "$digit" digit
has '"checked":256,"admitted":256}'
"$author" focus "$digit" digit > "$work/focus"
snapshot=$(awk 'NR == 1 { print $2 }' "$work/focus")
"$author" change "$digit" > "$draft" <<EOF
(change $snapshot (set digit (body (and (le 49 ch) (le ch 57)))))
EOF
reject refuted returned "$digit" digit "$draft"
has '"returned":1,'
has '"input":[48],"before":true,"after":false'

established "$inspect" permission
has '"checked":16777216,"admitted":16777216}'
sed 's/) 45 letter/) 46 letter/' "$inspect" > "$draft"
reject refuted returned "$inspect" @89f6729eb1f8569da83c9e742f58429e "$draft"
has '"returned":1679616,'
established "$inspect" aligned
established "$inspect" fits
has '"checked":79228162514264337593543950336,'
sed 's/(le offset used)/(gt used offset)/' "$inspect" > "$draft"
reject refuted returned "$inspect" fits - < "$draft"
has '"returned":4294967296,'
has '"input":[0, 0, 0],"before":true,"after":false'
sed 's/(and (le offset used) (le size (sub used offset)))/(le size (sub used offset))/' "$inspect" > "$draft"
reject refuted body_fault "$inspect" fits "$draft"
has '"side":"draft"'
has '"failing_inputs":39614081247908796759917199360,'
sed 's/(label fits)/(label renamed)/; s/(label aligned)/(label fits)/' "$inspect" > "$draft"
established "$inspect" fits "$draft"
has '"returned":0,'
reject unknown signature "$inspect" word
reject unknown missing_target "$inspect" fits "$cases"
reject unknown invalid_program compiler/fixtures/cycle.apace left

# Compare an independent native loop over every pair with the symbolic count.
"$author" build "$cases" "$work/oracle"
"$work/oracle" < /dev/null > "$work/count"
hits=$(od -An -tu4 "$work/count" | tr -d ' ')
test "$hits" = 60704
"$author" canon "$cases" > "$base"
sed '/(label mix)/s/(body .*/(body 0))/' "$base" > "$draft"
reject refuted returned "$base" mix "$draft"
has "\"returned\":$hits,"
established "$cases" total
has '"admitted":32896}'
sed 's/(ensure (eq result (add x y)))/(ensure true)/' "$base" > "$draft"
reject refuted added "$base" total "$draft"
has '"returned":0,"added_pairs":8388480,"removed_pairs":0,'
reject refuted removed "$draft" total "$base"
has '"added_pairs":0,"removed_pairs":8388480,'
sed 's/(ensure (eq result x))/(ensure true)/' "$base" > "$draft"
reject refuted added "$base" wide "$draft"
has '"added_pairs":340282366841710300949110269838224261120,'
sed 's/(label total)/(label mix)/' "$base" > "$draft"
reject unknown ambiguous_target "$draft" mix

subject "$base" '' bool true result 'true'
established "$base" test
has '"checked":1,"admitted":1}'
subject "$draft" '(x u8)' bool true true true
reject unknown interface "$base" test "$draft"
subject "$base" '(x u8)' bool '(gt x 0)' true true
reject refuted gained "$base" test "$draft"
has '"gained":1,'
reject refuted lost "$draft" test "$base"
has '"lost":1,'
subject "$base" '(b bool) (x u8)' bool true '(eq result b)' '(not (not b))'
established "$base" test
has '"checked":512,"admitted":512}'
subject "$draft" '(c bool) (y u8)' bool true '(eq result c)' '(if c true false)'
established "$base" test "$draft"
subject "$base" '(x u8)' u8 false true x
reject refuted empty_domain "$base" test
subject "$base" '(x u8)' u8 '(eq (sub x 1) 0)' true x
reject refuted require_fault "$base" test
has '"input":[0]'
subject "$base" '(x u8)' u8 true '(le x (add result 1))' x
reject refuted post_fault "$base" test
has '"failing_pairs":256,'
has '"result":255'
# All 96 input bits and 32 hypothetical result bits contribute to the count.
subject "$base" '(x u32) (y u32) (z u32)' u32 true \
    '(eq result (shl result (u32 32)))' '(u32 1)'
reject refuted post_fault "$base" test
has '"failing_pairs":340282366920938463463374607431768211456,'
subject "$base" '(x u8)' u8 true '(eq result 0)' x
reject refuted ensure "$base" test
has '"failing_inputs":255,'
subject "$base" '(x u8)' u8 true true '(let unused (add x 1) x)'
reject refuted body_fault "$base" test
has '"input":[255]'
subject "$base" '(x u8)' u8 true true '(convert u8 (add (convert u32 x) (u32 1)))'
reject refuted body_fault "$base" test
has '"input":[255]'
subject "$base" '(x u8)' u8 true true '(shl x (u32 256))'
reject refuted body_fault "$base" test
has '"failing_inputs":256,'
subject "$base" '(x u32)' u32 true true '(add x (u32 1))'
reject refuted body_fault "$base" test
has '"input":[4294967295]'
subject "$base" '(x u8)' bool true true '(or (eq x 0) (and (le x 7) (gt (shr 255 x) (sub x 1))))'
established "$base" test
subject "$base" '(x u8)' u8 true true '(if true x (loop (v x) (i (range 1)) (next v) (finish v)))'
reject unknown expression "$base" test
subject "$base" '(x u32) (y u32) (z u32) (flag bool)' bool true true flag
reject unknown signature "$base" test
subject "$base" '(x u32) (y u32)' bool true true '(eq (shl x 16) y)'
reject unknown work_limit "$base" test
# A 497-node guarantee is read twice. One require and three body nodes fill
# all 998 expression slots. One more node must report an incomplete check.
limit=$(awk 'BEGIN {
    s = out = "true"
    for (i=1; i<=7; i++) {
        s = "(and " s " " s ")"
        if (i >= 3) out = "(and " out " " s ")"
    }
    print out
}')
subject "$base" '' bool true "$limit" '(not (not true))'
established "$base" test
subject "$base" '' bool true "$limit" '(not (not (not false)))'
reject unknown expression "$base" test
many=$(awk 'BEGIN { s = "true"; for (i=0;i<8;i++) s = "(and " s " " s ")"; print s }')
subject "$base" '' bool true "$many" true
reject unknown expression "$base" test
subject "$base" '' bool true true "(if true (if true $many $many) $many)"
reject unknown token_limit "$base" test

# Check every byte pair against repeated addition and subtraction. The oracle
# examines every output bit or fault, including division and remainder by zero.
sed 's/(export run)/(export)/' verification/scalar/checker.apace > "$work/arithmetic.apace"
cat verification/scalar/tests/arithmetic.apace >> "$work/arithmetic.apace"
"$author" build "$work/arithmetic.apace" "$work/arithmetic"
"$work/arithmetic" < /dev/null > "$work/actual"
printf '\001' > "$work/expected"
cmp "$work/expected" "$work/actual"
established compiler/conformance/packets.apace marker
has '"checked":65536,"admitted":65536}'
compiler/macos/build.sh assemble --draft > "$work/mac.apace"
established "$work/mac.apace" fault_at
has '"checked":4294967296,"admitted":8}'
established "$work/mac.apace" log_base
has '"admitted":2017612633061982208}'
established "$work/mac.apace" child_role
has '"admitted":1208925819614629174706176}'

# Exercise the bounds of both checkers, including the last wire in the last
# possible row. A narrowed precondition must not make a broken check pass.
cat verification/core.apace verification/check.apace > "$work/planner.apace"
established "$work/planner.apace" row_at
has '"admitted":32}'
established "$work/planner.apace" member
has '"admitted":137438953472}'
established "$work/planner.apace" byte_of
has '"admitted":17179869184}'
established "$work/planner.apace" relative
has '"admitted":9223372043297226751}'
worker=verification/scalar/checker.apace
established "$worker" fault_at
has '"admitted":1024}'
established "$worker" operand
has '"admitted":522240}'
established "$worker" number_at
has '"admitted":32768}'
established "$worker" test_row
has '"admitted":15}'

subject "$base" '(x u8) (y u8)' u8 true true '(mul x y)'
reject refuted body_fault "$base" test
has '"failing_inputs":63568,'
subject "$base" '(x u8) (y u8)' u8 '(or (eq y 0) (le x (div 255 y)))' '(eq result (mul x y))' '(mul x y)'
established "$base" test
has '"admitted":1968}'
for op in div rem; do
    subject "$base" '(x u8) (y u8)' u8 true true "($op x y)"
    reject refuted body_fault "$base" test
    has '"failing_inputs":256,'
    subject "$base" '(x u8) (y u8)' u8 '(gt y 0)' true "($op x y)"
    established "$base" test
    has '"admitted":65280}'
done
subject "$base" '(x u8) (y u8)' u8 true '(eq result x)' \
    '(if (eq y 0) x (add (mul (div x y) y) (rem x y)))'
established "$base" test
subject "$base" '(x u8)' u8 true true '(mul 0 (div x 0))'
reject refuted body_fault "$base" test
has '"failing_inputs":256,'
subject "$base" '(x u8)' u8 true '(eq (div x result) x)' 1
reject refuted post_fault "$base" test
has '"failing_pairs":256,'
has '"result":0'
subject "$base" '(x u8)' u8 '(eq (rem 1 x) 0)' true x
reject refuted require_fault "$base" test
has '"input":[0]'

# A base-10 round trip must also work on the last partial block of u32 values.
subject "$base" '(x u32)' u32 true true x
subject "$draft" '(x u32)' u32 true true '(add (mul (div x (u32 10)) (u32 10)) (rem x (u32 10)))'
established "$base" test "$draft"
has '"returned":0,'
subject "$base" '(x u32)' u32 '(le x (u32 429496730))' true '(mul (u32 10) x)'
reject refuted body_fault "$base" test
has '"failing_inputs":1,'
has '"input":[429496730]'
subject "$base" '(x u32)' u32 true '(eq result (shr x 3))' '(div x (u32 8))'
established "$base" test
subject "$base" '(x u32)' u32 true '(eq result (band x (u32 7)))' '(rem x (u32 8))'
established "$base" test
subject "$base" '(x u32) (y u32)' u32 true true '(mul x y)'
reject unknown work_limit "$base" test
verification/scalar/tests/references.sh
echo 'Scalar checks passed.'
