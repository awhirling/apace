#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
w=$(mktemp -d "${TMPDIR:-/tmp}/apace-structured.XXXXXXXX")
trap 'rm -rf "$w"' EXIT
trap 'exit 1' HUP INT TERM
a=apps/author/apace-author
src=docs/fixtures/reverse.apace
"$a" focus "$src" exchange > "$w/focus"
base=$(awk 'NR==1 {print $2}' "$w/focus")
change() { printf '(change %s %s)\n' "$base" "$2" | "$a" change "$src" > "$w/$1"; }
has() { grep -Fq "$1" "$w/out" || { cat "$w/out" >&2; exit 1; }; }
reject() {
    status=$1; shift
    rc=0
    "$a" prove "$@" --json > "$w/out" || rc=$?
    test "$rc" = 1
    has "\"status\":\"$status\""
}
"$a" prove "$src" reverse_input
"$a" prove compiler/fixtures/borrow.apace main
"$a" prove compiler/fixtures/options.apace choose
for fn in choice invert; do "$a" prove verification/scalar/checker.apace "$fn"; done
change reordered '(set exchange (body (put (put src 1 (at src 0)) 0 (at src 1))))'
export APACE_TASK_DIR="$w/tasks"
task=$(printf '(task reverse (base %s) (mode develop) (write exchange body) (preserve exports))\n' "$base" |
    "$a" issue "$src" 2> "$w/log")
grep -Fq 'Structured baseline' "$w/log"
printf '(change %s (task %s) (set exchange (body (put (put src 1 (at src 0)) 0 (at src 1)))))\n' "$base" "$task" |
    "$a" verify "$src" "$task" > "$w/verified" 2> "$w/log"
cmp "$w/reordered" "$w/verified"
if printf '(task fix (base %s) (mode develop) (write exchange body) (preserve exports) (replace reverse_input (when true) (expect none)))\n' "$base" |
    "$a" issue "$src" > "$w/issued" 2> "$w/log"; then exit 1; fi
test ! -s "$w/issued"
grep -Fq 'Repair cases require a planner' "$w/log"
"$a" impact "$src" "$w/reordered" --json > "$w/report"
grep -Fq '"established":2,"refuted":0,"unknown":0' "$w/report"
"$a" reconcile "$src" "$src" "$w/reordered" > "$w/out"
cmp "$w/reordered" "$w/out"
change wrong '(set exchange (body src))'
reject refuted "$w/wrong" exchange
has '"side":"base","reason":"ensure","example":{"input":{"src":[0,128]},"returned":[0,128],"condition":"(eq (at result 0) (at src 1))"}'
has '"projection":{'
has '"source_inputs":65536,"failing_inputs":65280'
grep -Eq '"translation":"[0-9a-f]{64}"' "$w/out"
rc=0
"$a" prove "$src" exchange "$w/wrong" > "$w/out" || rc=$?
test "$rc" = 1
has 'Draft exchange returned [0, 128] for src=[0, 128].'
has 'Failed condition  (eq (at result 0) (at src 1))'
if grep -Eq 'projection|inputs checked|returned value 0' "$w/out"; then exit 1; fi
reject unknown "$w/wrong" reverse_input
has '"reason":"helper","side":"base","helper":{"target":"@10c2a6fd09ac47038126bd6856af5c77","label":"exchange"'
has '"status":"refuted","reason":"ensure","example":{"input":{"src":[0,128]},"returned":[0,128]'
rc=0
"$a" impact "$src" "$w/wrong" --json > "$w/out" || rc=$?
test "$rc" = 1
has '"established":0,"refuted":1,"unknown":1'
has '"status":"refuted","side":"draft","reason":"ensure","example":{"input":{"src":[0,128]},"returned":[0,128]'
has '"reason":"helper","side":"draft","helper":{"target":"@10c2a6fd09ac47038126bd6856af5c77","label":"exchange"'
# Equality of returned answers alone misses the extra allowed results.
loose='(set exchange (contract (in (src (array u8 2))) (out (array u8 2)) (require true) (ensure true)))'
change loose "$loose"
change identity "$loose (set exchange (body src))"
"$a" prove "$w/identity" exchange > "$w/out"
has 'The guarantee permits every result.'
reject refuted "$src" exchange "$w/loose"
has '"guarantee":"expression","draft":'
has '"guarantee_after":"literal_true"'
has '"reason":"added","example":{"input":{"src":[0,0]},"result":[0,128]}'
reject refuted "$w/loose" exchange "$src"
has '"reason":"removed","example":{"input":{"src":[0,0]},"result":[0,128]}'
reject refuted "$w/identity" exchange "$w/loose"
has '"reason":"returned","example":{"input":{"src":[0,128]},"before":[0,128],"after":[128,0]}'
# A guarantee must be defined even for a result the body never returns.
change partial '(set exchange (contract (in (src (array u8 2))) (out (array u8 2)) (require true)
   (ensure (or (eq (at src 0) (at result 1)) (eq (at result 2) 0)))))'
reject refuted "$w/partial" exchange
has '"reason":"post_fault","example":{"input":{"src":[0,0]},"result":[0,128]}'
# Discarded operands can fault. Guarded dynamic updates must not.
change fault "$loose (set exchange (body (let ignored (at src (at src 0)) src)))"
reject refuted "$w/fault" exchange
has '"reason":"body_fault","example":{"input":{"src":[128,0]}}'
change guarded "$loose (set exchange (body (let i (at src 0) (if (le i 1) (put src i (at src i)) src))))"
"$a" prove "$w/identity" exchange "$w/guarded"
change large '(add (fn huge (export) (contract (in (src (array u8 1000))) (out u32) (require true) (ensure true)) (body (len src))))
    (add (fn dependent (export) (contract (in) (out u32) (require true) (ensure true)) (body (call huge (fill u8 1000 1)))))'
reject unknown "$w/large" huge
has '"reason":"projection"'
reject unknown "$w/large" dependent
has '"reason":"helper","side":"base","helper":{"target":"@'
has '"label":"huge","snapshot":'
has '"guarantee":"literal_true","status":"unknown","reason":"projection","projection":null'
# Exercise both option tags, record names, high bytes and a failing
# second conjunct. The prospective input has no meaningful payload.
change sample '(add (type packet (shape (record (value u8) (index u32)))))
    (add (fn sample (export)
        (contract (in (src (array u8 4)) (previous (option u8))) (out (pair (option $packet) (array u8 4)))
          (require (and (match previous (none true) ((some n) false)) (eq (at src 3) 255)))
          (ensure (and true (eq (at (second result) 1) 0))))
        (body (pair (some (make $packet (value 77) (index (u32 4294967295)))) (put src 1 98)))))'
reject refuted "$w/sample" sample
has '"input":{"src":[0,0,0,255],"previous":null},"returned":[{"some":{"value":77,"index":4294967295}},[0,98,0,255]],"condition":"(eq (at (second result) 1) 0)"'
echo 'Array, record, option, pair, strict evaluation and contract comparisons passed.'
