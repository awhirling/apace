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
reject refuted ensure "$digit" digit "$draft"
has '"failing_inputs":1,'
has '"input":[48],"returned":false'

established "$inspect" permission
has '"checked":16777216,"admitted":16777216}'
sed 's/) 45 letter/) 46 letter/' "$inspect" > "$draft"
reject refuted ensure "$inspect" @89f6729eb1f8569da83c9e742f58429e "$draft"
has '"failing_inputs":1679616,'
established "$inspect" aligned
established "$inspect" fits
has '"checked":79228162514264337593543950336,'
sed 's/(le offset used)/(gt used offset)/' "$inspect" > "$draft"
reject refuted ensure "$inspect" fits - < "$draft"
has '"failing_inputs":4294967296,'
has '"input":[0, 0, 0],"returned":false'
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
subject "$base" '(x u8)' u8 true true '(if true x (loop (v x) (i (range x)) (next v) (finish v)))'
reject unknown expression "$base" test
subject "$base" '(x u32) (y u32) (z u32) (flag bool)' bool true true flag
established "$base" test
has '"checked":158456325028528675187087900672,'
# All eight arguments and a prospective result can be 32-bit words.
eight='(a u32) (b u32) (c u32) (d u32) (e u32) (f u32) (g u32) (h u32)'
subject "$base" "$eight" u32 true '(eq result h)' h
established "$base" test
has '"checked":115792089237316195423570985008687907853269984665640564039457584007913129639936,"admitted":115792089237316195423570985008687907853269984665640564039457584007913129639936}'
subject "$draft" "$eight" u32 true '(eq result h)' '(bxor h (u32 0))'
established "$base" test "$draft"
has '"returned":0,'
subject "$draft" "$eight" u32 true true h
reject refuted added "$base" test "$draft"
has '"added_pairs":497323236293994552918066052723249855091768242944077732774823412853701913004620245893120,'
subject "$base" "$eight" u32 true '(eq result (shl result (u32 32)))' a
reject refuted post_fault "$base" test
has '"failing_pairs":497323236409786642155382248146820840100456150797347717440463976893159497012533375533056,'
# One failing pair forces the witness to visit all 288 ranks.
gate='(eq result (u32 4294967295))'
for field in h g f e d c b a; do
    gate="(and (eq $field (u32 4294967295)) $gate)"
done
subject "$base" "$eight" u32 true "(if $gate (eq result (add result (u32 1))) true)" a
reject refuted post_fault "$base" test
has '"failing_pairs":1,'
has '"input":[4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295, 4294967295],"result":4294967295'
subject "$base" "$eight" u32 true true '(add h (u32 1))'
reject refuted body_fault "$base" test
has '"failing_inputs":26959946667150639794667015087019630673637144422540572481103610249216,'
has '"input":[0, 0, 0, 0, 0, 0, 0, 4294967295]'
subject "$base" "$eight" u32 true true h
subject "$draft" "$eight" u32 true true '(if (eq h (u32 2147483648)) (u32 7) h)'
reject refuted returned "$base" test "$draft"
has '"returned":26959946667150639794667015087019630673637144422540572481103610249216,'
has '"input":[0, 0, 0, 0, 0, 0, 0, 2147483648],"before":2147483648,"after":7'

# The last comparison is expensive but cannot fault. Its value matters
# when checking a guarantee on the result or comparing two versions.
wide_value='(eq (shl x 16) y)'
subject "$base" '(x u32) (y u32)' bool true true "$wide_value"
established "$base" test
has '"checked":18446744073709551616,"admitted":18446744073709551616}'
subject "$draft" '(x u32) (y u32)' bool true true false
reject unknown work_limit "$base" test "$draft"
subject "$base" '(x u32) (y u32)' bool true result "$wide_value"
reject unknown work_limit "$base" test
# Checking only for faults still needs strict bindings, control decisions
# and every operand of a checked operation.
subject "$base" '(x u32) (y u32)' bool true true \
    "(let ignored (sub x (u32 1)) $wide_value)"
reject refuted body_fault "$base" test
has '"failing_inputs":4294967296,'
has '"input":[0, 0]'
subject "$base" '(x u8)' bool true true \
    '(let top (eq x 255) (and top (eq (add x 1) 0)))'
reject refuted body_fault "$base" test
has '"failing_inputs":1,"example":{"input":[255]}'
subject "$base" '(x u8)' bool true true '(or (gt x 0) (eq (div 1 x) 0))'
reject refuted body_fault "$base" test
has '"failing_inputs":1,"example":{"input":[0]}'
subject "$base" '(x u8)' u8 true true '(if (gt x 0) (shr x 8) 0)'
reject refuted body_fault "$base" test
has '"failing_inputs":255,'
subject "$base" '(x u8)' u8 true true '(let shift (band x 15) (shl 1 shift))'
reject refuted body_fault "$base" test
has '"failing_inputs":128,'
subject "$base" '(x u8)' u8 true true '(if (gt x 0) (div 1 x) 0)'
established "$base" test
subject "$base" '(x u8)' u8 true false '(bxor x 255)'
reject refuted ensure "$base" test
has '"input":[0],"returned":255'
# The loop counts set bits below a cutoff. Independently divide by two
# and take remainders in a native executable on every byte pair.
loops=verification/scalar/tests/loops.apace
"$author" format "$loops" > "$work/formatted"
cmp "$loops" "$work/formatted"
"$author" focus "$loops" prefix > "$work/focus"
tag=$(awk 'NR == 1 { print $2 }' "$work/focus")
"$author" change "$loops" > "$draft" <<CHANGE
(change $tag
  (set prefix
    (body
      (loop (ones 0) (i (range 8))
        (if (gt i n)
          (stop ones)
          (let mask (shl 1 i)
            (if (eq (band x mask) 0) (next ones) (next (add ones 1)))))
        (finish ones)))))
CHANGE
"$author" build "$loops" "$work/original"
"$author" build "$draft" "$work/changed"
"$work/original" < /dev/null > "$work/count"
test "$(od -An -tu4 "$work/count" | tr -d ' ')" = 0
"$work/changed" < /dev/null > "$work/count"
hits=$(od -An -tu4 "$work/count" | tr -d ' ')
test "$hits" = 1024
reject refuted returned "$loops" prefix "$draft"
has '"checked":65536,"admitted":65536,'
has "\"returned\":$hits,"

# Ignore unreachable faults but keep strict initializers, tests, assignments
# and local bindings even when the following expression ignores their value.
subject "$base" '(x u8)' u8 true '(eq result x)' \
    '(loop (v x) (i (range 0)) (next (div x 0)) (finish v))'
established "$base" test
subject "$base" '(x u8)' u8 true '(eq result x)' \
    '(loop (v x) (i (range 3)) (if (eq i 0) (stop x) (next (add v 1))) (finish (div x 0)))'
established "$base" test
for body in \
    '(loop (s (add x 1)) (i (range 0)) (next s) (finish 0))' \
    '(loop (s x) (i (range 2)) (if (eq i 0) (next (add s 1)) (stop 0)) (finish 0))' \
    '(loop (s x) (i (range 1)) (let unused (add x 1) (next s)) (finish 0))' \
    '(loop (s x) (i (range 1)) (if (eq (add x 1) 0) (next 0) (next 0)) (finish 0))'
do
    subject "$base" '(x u8)' u8 true true "$body"
    reject refuted body_fault "$base" test
    has '"failing_inputs":1,"example":{"input":[255]}'
done
subject "$base" '(x u8)' u8 true true '(loop (s x) (i (range 3)) (next (add s 1)) (finish 0))'
reject refuted body_fault "$base" test
has '"failing_inputs":3,'

# Nested loops keep the outer state and item visible. Operator spellings
# allowed as binders must resolve as names, including in the state clause.
subject "$base" '(x u8)' u8 true '(eq result (bxor x 4))' \
    '(loop (shl x) (i (range (u32 4)))
       (next (loop (inner shl) (convert (range (u8 3)))
         (next (bxor inner (add (convert u8 i) convert))) (finish inner)))
       (finish shl))'
established "$base" test
subject "$base" '(x u8)' bool true '(eq result (gt x 248))' \
    '(loop (v x) (i (range 7)) (if (eq v 255) (stop true) (next (add v 1))) (finish false))'
established "$base" test
subject "$base" '(x u8)' u8 true '(eq result (if (gt x 3) 0 (if (eq (band x 1) 0) 1 2)))' \
    '(loop (v true) (i (range 4)) (if (eq x i) (stop (if v 1 2)) (next (not v))) (finish 0))'
established "$base" test
subject "$base" '(x u8)' u8 true '(eq result x)' \
    '(loop (v 0) (i (range (u32 4294967295))) (if (eq x 0) (stop v) (stop x)) (finish 0))'
established "$base" test

# A dynamic bound or an unsupported value in the skipped step is outside
# the profile. An oversized unrolling must also fail without a verdict.
for body in \
    '(loop (s x) (i (range x)) (next s) (finish s))' \
    '(loop (s x) (i (range 0)) (next (first (pair x x))) (finish s))' \
    '(loop (s x) (i (range (u32 4294967295))) (next s) (finish s))'
do
    subject "$base" '(x u8)' u8 true true "$body"
    reject unknown expression "$base" test
done

# This fixed loop leaves two slots in the expression table. Check that
# the unrolled body and the surrounding expression share the same budget.
repeat='(loop (v true) (i (range 198)) (next v) (finish v))'
subject "$base" '' bool true true "(not (not $repeat))"
established "$base" test
subject "$base" '' bool true true "(not (not (not $repeat)))"
reject unknown expression "$base" test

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
# The offset only needs room for bit - 1 when both row and bit are nonzero.
established verification/scalar/checker.apace shifted_bit
has '"checked":340282366920938463463374607431768211456,"admitted":170141183618925556714099118722993094656}'
established compiler/conformance/packets.apace marker
has '"checked":65536,"admitted":65536}'
compiler/macos/build.sh assemble --draft > "$work/mac.apace"
for fn in close_copy copy_width immediate_words; do established "$work/mac.apace" "$fn"; done
for fn in kind_width barrel_stages; do established verification/scalar/checker.apace "$fn"; done
for fn in digit space letter task_mode name_token; do established apps/author/author.apace "$fn"; done
apps/inspect/build.sh --source > "$work/inspector.apace"
established "$work/inspector.apace" mach_zero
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
# Calls bind aliases locally in each body. Two distinct functions in this
# fixture use the same alias, and one call has no arguments.
calls=verification/scalar/tests/calls.apace
established "$calls" choose
has '"checked":512,"admitted":512}'
"$author" focus "$calls" choose > "$work/focus"
call_base=$(awk 'NR == 1 { print $2 }' "$work/focus")
change_calls() {
    printf '(change %s %s)\n' "$call_base" "$1" > "$work/change"
    "$author" change "$calls" < "$work/change" > "$draft"
}
change_calls '(set choose (body (if active x 0)))'
established "$calls" choose "$draft"
established "$draft" choose "$calls"
change_calls '(set choose (body (if active (call restore (call predecessor x) (call predecessor x) 0) 0)))'
reject refuted body_fault "$calls" choose "$draft"
has '"side":"draft","failing_inputs":1,"example":{"input":[0, true]}'
# An unused parameter still evaluates its argument once on the selected path.
change_calls '(set choose (body (if active (call keep x (add x 1)) 0)))'
reject refuted body_fault "$draft" choose
has '"failing_inputs":1,"example":{"input":[255, true]}'
change_calls '(set choose (body (if (and active (or true (eq (call predecessor 0) x))) x 0)))'
established "$calls" choose "$draft"
# Nested calls to the same ID need independent argument and local bindings.
change_calls '(set choose (body (if active (if (gt x 1)
    (call successor (call successor (call predecessor (call predecessor x)))) x) 0)))'
established "$calls" choose "$draft"
# The root stays unverified if a used helper is broken or outside the profile.
# This counterexample belongs to predecessor, even though choose skips the call.
change_calls '(set choose (body (if active x (if false (call predecessor 1) 0))))
    (set predecessor (body n))'
reject unknown helper "$calls" choose "$draft"
has '"side":"draft","helper":'
has '"label":"predecessor"'
has '"status":"refuted","checked":256,"reason":"ensure","failing_inputs":255'
change_calls '(set predecessor (body (loop (v n) (i (range 1)) (next (sub v 1)) (finish v))))'
established "$calls" choose "$draft"
change_calls '(set predecessor (body (loop (v n) (i (range n)) (next (sub v 1)) (finish v))))'
reject unknown helper "$draft" choose
has '"status":"unknown","reason":"expression"'
change_calls '(set choose (body (use extra predecessor) (if active x 0)))
    (set predecessor (body (loop (v n) (i (range n)) (next (sub v 1)) (finish v))))'
established "$draft" choose
# Rebinding a local name to a different ID can alter valid calls.
change_calls '(set keep (body (use get predecessor) (if (eq x 0) 0 (call get x))))
    (set keep (contract (in (x u8) (ignored u8)) (out u8) (require true) (ensure true)))'
cp "$draft" "$base"
change_calls '(set keep (body (use get successor) (if (eq x 255) 0 (call get x))))
    (set keep (contract (in (x u8) (ignored u8)) (out u8) (require true) (ensure true)))'
reject refuted returned "$base" keep "$draft"
has '"returned":65536,'
# Exercise the exact graph limit before rejecting one more reachable ID.
for depth in 32 33; do
    cat docs/fixtures/reverse.apace > "$work/chain"
    awk -v n="$depth" 'BEGIN {
        for (i=1; i<=n; i++) {
            printf "(fn @71%030d (label node%d) (export) (contract (in) (out u8) (require true) (ensure true)) (body ", i, i
            if (i<n) printf "(use proceed @71%030d) (call proceed)", i+1
            else printf "0"
            print "))"
        }
    }' >> "$work/chain"
    if [ "$depth" = 32 ]; then established "$work/chain" node1
    else reject unknown call_limit "$work/chain" node1; fi
done
# In a batch the same overlong closure must leave the next 32 intact.
run 1 "$work/chain" --all
has '"established":32,"refuted":0,"unknown":1,'
has '"reason":"call_limit"'
# Reusing each helper twice keeps the graph small but doubles its expansion.
sed 's/(call proceed)/(bor (call proceed) (call proceed))/' "$work/chain" > "$work/shared"
established "$work/shared" node27
reject unknown expression "$work/shared" node26
established "$work/planner.apace" result_type
has '"admitted":8589934592}'
established "$worker" bit_width
has '"admitted":38654705664}'
verification/scalar/tests/references.sh
verification/scalar/tests/impact.sh
verification/scalar/tests/batch.sh
verification/scalar/tests/reconcile.sh
echo 'Scalar checks passed.'
