#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
tool=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/author-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

reject() {
    reason=$1
    shift
    status=0
    "$tool" "$@" > "$work/rejected" 2> "$work/error" || status=$?
    if [ "$status" != 1 ] || [ -s "$work/rejected" ] || ! grep -Fq "$reason" "$work/error"; then
        echo "Expected '$reason' from $*" >&2
        cat "$work/error" >&2
        exit 1
    fi
}
snapshot() {
    "$tool" list "$1" > "$work/index"
    awk 'NR == 1 {print $2}' "$work/index"
}

# Preserve all canonical bytes, including local aliases and declaration order by ID.
for file in compiler/b.apace bootstrap/planner.apace bootstrap/expander.apace \
    compiler/fixtures/*.apace docs/fixtures/reverse.apace docs/fixtures/staged.apace \
    apps/inspect/inspect.apace; do
    "$tool" format "$file" > "$work/pretty"
    "$tool" canon "$work/pretty" > "$work/roundtrip"
    cmp "$file" "$work/roundtrip"
done
"$tool" format apps/author/author.apace > "$work/pretty"
cmp apps/author/author.apace "$work/pretty"
"$tool" check "$work/pretty"
"$tool" check compiler/b.apace
reject 'call cycles' check compiler/fixtures/cycle.apace
reject 'types' check compiler/fixtures/nominal.apace
# The failing call is in the last canonical record. Move it before the
# others and change the layout. The error must point at its original ID.
{
    head -n 1 compiler/fixtures/cycle.apace
    tail -n 1 compiler/fixtures/cycle.apace | sed 's/(use left /&\
  /'
    sed -n '2,3p' compiler/fixtures/cycle.apace
} > "$work/reordered"
reject ':3:3:' check "$work/reordered"

# A zero in the middle still occupies an index. Keep high bytes and the final LF.
expr=$(printf 'A\000\377\n' | "$tool" bytes 6)
test "$expr" = '(put (put (put (fill u8 6 0) 0 65) 2 255) 3 10)'
test "$("$tool" bytes 0 < /dev/null)" = '(fill u8 0 0)'
test "$("$tool" bytes 4294967295 < /dev/null)" = '(fill u8 4294967295 0)'
for n in '' 01 -1 '1 2' 4294967296 100000000000000000000; do
    reject 'Expected a length' bytes "$n" < /dev/null
done
printf 'A\000' | reject 'exceeds the array length' bytes 1
printf '%253s' A | reject 'at most 252' bytes 300

# A full prefix fits in a body replacement. Repeated rows must survive od.
"$tool" init - > "$work/template" <<'EOF'
(apace 0)
(fn text (export)
  (contract (in) (out (array u8 254)) (require true) (ensure true))
  (body (fill u8 254 0)))
(fn main (export run)
  (contract (in (data (array u8 1)) (used u32))
    (out (pair u8 (pair (array u8 254) u32))) (require true) (ensure true))
  (body (pair 0 (pair (call text) (u32 254)))))
EOF
rev=$(snapshot "$work/template")
expr=$(printf '%250s\377\n' A | "$tool" bytes 254)
"$tool" change "$work/template" > "$work/filled" <<EOF
(change $rev (set text (body $expr)))
EOF
"$tool" build "$work/filled" "$work/emit"
"$work/emit" < /dev/null > "$work/actual"
printf '%250s\377\n\000\000' A > "$work/expected"
cmp "$work/expected" "$work/actual"

# Bind forward references, reuse persistent IDs and keep bodies out of other functions' focus.
"$tool" init apps/author/tests/flip.draft > "$work/source"
"$tool" init "$work/source" > "$work/repeated"
cmp "$work/source" "$work/repeated"
"$tool" focus "$work/source" main > "$work/focus"
grep -Fq '(type cell (shape (record (value u8))))' "$work/focus"
grep -Fq '(use invert invert)' "$work/focus"
grep -Fq '(in (entry $cell))' "$work/focus"
test "$(grep -c '(body' "$work/focus")" = 1
test "$(awk 'NR == 1 {print $2}' "$work/focus")" = "$(snapshot "$work/source")"
"$tool" check "$work/source"
rev=$(snapshot "$work/source")
cat <<EOF | "$tool" change "$work/source" > "$work/extended"
(change $rev
  (set invert (body (call complement entry)))
  (add (fn complement (export)
    (contract (in (x \$cell)) (out u8) (require true) (ensure true))
    (body (bnot (field x value))))))
EOF
"$tool" check "$work/extended"
"$tool" focus "$work/extended" invert > "$work/focus"
grep -Fq '(use complement complement)' "$work/focus"
grep -Fq '(in (x $cell))' "$work/focus"
if grep -Fq '(fn main' "$work/focus"; then exit 1; fi
"$tool" format "$work/source" > "$work/flip.apace"
"$tool" build "$work/flip.apace" "$work/byte inverter"
test -x "$work/byte inverter"
if [ "$(uname -s)" = Darwin ]; then codesign --verify --strict "$work/byte inverter"; fi
printf A | "$work/byte inverter" > "$work/actual"
printf '\276' > "$work/expected"
cmp "$work/expected" "$work/actual"
reject 'new output path' build "$work/source" "$work/source"
cmp "$work/source" "$work/repeated"
ln -s "$work/missing" "$work/link"
reject 'new output path' build "$work/source" "$work/link"
test ! -e "$work/missing"
reject ':3:3:' build "$work/reordered" "$work/broken"
test ! -e "$work/broken"
"$tool" build - "$work/second" < "$work/extended"
printf A | "$work/second" > "$work/actual"
cmp "$work/expected" "$work/actual"

# The binding from the old body wins even after a rename and the addition of a namesake.
src=docs/fixtures/reverse.apace
"$tool" callers "$src" exchange > "$work/callers"
old=$(awk 'NR == 1 { print $2 }' "$work/callers")
cat > "$work/change" <<EOF
(change $old
  (set exchange (label swapped))
  (set reverse_input (body (pair 0 (pair (call flip input) used))))
  (add (fn flip (export) (contract (in) (out bool) (require true) (ensure true)) (body true))))
EOF
"$tool" change "$src" < "$work/change" > "$work/changed"
grep -Fq '(use flip @10c2a6fd09ac47038126bd6856af5c77)' "$work/changed"
"$tool" check "$work/changed"
reject 'Stale snapshot' change "$work/changed" < "$work/change"
test "$(snapshot "$src")" = "$old"
printf '(change %s (set exchange (label reverse_input)))' "$old" | "$tool" change "$src" > "$work/dup"
reject 'Ambiguous label' focus "$work/dup" reverse_input
"$tool" focus "$work/dup" @be55317a27744f08a522b08f10bb2f76 > "$work/focus"
grep -Fq '(use flip @10c2a6fd09ac47038126bd6856af5c77)' "$work/focus"

# Follow actual calls through local aliases. Multiple paths to the same caller
# count once. An unused binding does not make its owner or callers reachable.
unit='(export) (contract (in (src (array u8 2))) (out (array u8 2)) (require true) (ensure true))'
"$tool" change "$src" > "$work/graph" <<EOF
(change $old
  (add (fn twice $unit
    (body (use go exchange) (use spare exchange) (call go (call go src)))))
  (add (fn bridge $unit (body (call twice src))))
  (add (fn mixed $unit
    (body (use route bridge) (use near exchange) (call route (call near src)))))
  (add (fn skipped $unit (body (use idle exchange) src)))
  (add (fn detached $unit (body (use exchange skipped) (call exchange src)))))
EOF
"$tool" check "$work/graph"
"$tool" callers "$work/graph" exchange > "$work/callers"
"$tool" callers - @10c2a6fd09ac47038126bd6856af5c77 < "$work/graph" > "$work/by-id"
cmp "$work/callers" "$work/by-id"
grep -Fxq "(callers $(snapshot "$work/graph")" "$work/callers"
grep -Fq '(target exchange @10c2a6fd09ac47038126bd6856af5c77)' "$work/callers"
grep -Fq '(direct reverse_input @be55317a27744f08a522b08f10bb2f76)' "$work/callers"
grep -Fq '(direct twice @' "$work/callers"
grep -Fq '(direct mixed @' "$work/callers"
grep -Fq '(transitive bridge @' "$work/callers"
grep -q '(unused twice @.* spare)' "$work/callers"
grep -q '(unused skipped @.* idle)' "$work/callers"
test "$(wc -l < "$work/callers")" -eq 8
"$tool" callers "$work/graph" reverse_input > "$work/callers"
test "$(wc -l < "$work/callers")" -eq 2
reject 'must be a function' callers "$work/source" cell
reject 'Unknown definition' callers "$src" absent
reject 'Ambiguous label' callers "$work/dup" reverse_input
"$tool" callers "$work/dup" @10c2a6fd09ac47038126bd6856af5c77 > "$work/callers"
grep -Fq '(direct reverse_input @be55317a27744f08a522b08f10bb2f76)' "$work/callers"

# Read cyclic drafts without reporting the queried function as its own caller.
cycle=compiler/fixtures/cycle.apace
"$tool" change "$cycle" > "$work/cycle" <<EOF
(change $(snapshot "$cycle") (set left (body (call right))) (set right (body (call left))))
EOF
"$tool" callers "$work/cycle" left > "$work/callers"
grep -Fq '(direct right @' "$work/callers"
test "$(wc -l < "$work/callers")" -eq 3

# Both documented edits are ordinary whole-part replacements.
plans=verification/fixtures
rev=$(snapshot "$plans/base.apace")
a='(set plan_write (body (use step advance) (call step size sent count)))'
b='(set advance
     (contract (in (size u8) (sent u8) (count u8))
       (out (option u8)) (require (and (le sent size) (le count (sub size sent))))
       (ensure (eq result (some (add sent count))))))
   (set advance (body (some (add sent count))))'
for variant in a b ab; do
    case $variant in
        a) parts=$a ;;
        b) parts=$b ;;
        ab) parts="$b $a" ;;
    esac
    printf '(change %s %s)' "$rev" "$parts" | "$tool" change "$plans/base.apace" > "$work/$variant"
    cmp "$plans/$variant.apace" "$work/$variant"
done

# One trusted caller chooses a version. Only the change comes from the author.
export APACE_TASK_DIR="$work/tasks"
planner="$plans/base.apace"
caller=@027378efb0544b6e8ab934f4ae56f098
helper=@5437a6b4c7da4297a4812cd11e503825
task() {
    printf '(task simplify (base %s) (mode develop) %s (preserve exports))\n' "$rev" "$1"
}
proposal() {
    printf '(change %s (task %s)\n  %s)\n' "$rev" "$1" "$2"
}
guard=$(task '(write plan_write body)' | "$tool" issue "$planner")
step=$(task '(write advance contract body)' | "$tool" issue "$planner")
test "$guard" != "$step"
test "$step" = "$(task "(write $helper body) (write advance contract)" | "$tool" issue "$planner")"
grep -Fxq "(task simplify (base $rev) (mode develop) (write $caller body) (preserve exports exact))" \
    "$APACE_TASK_DIR/$guard"
"$tool" focus "$planner" plan_write "$guard" > "$work/scoped"
grep -Fq "(task $guard simplify)" "$work/scoped"
grep -Fq '(write plan_write body)' "$work/scoped"
grep -Fq '(preserve exports exact)' "$work/scoped"
grep -Fq '(fn advance' "$work/scoped"
test "$(grep -c '(body' "$work/scoped")" = 1
test "$(grep -c '(write ' "$work/scoped")" = 1
proposal "$guard" "$a" | "$tool" propose "$planner" "$guard" > "$work/proposed"
cmp "$work/a" "$work/proposed"
proposal "$step" "$b" | "$tool" propose "$planner" "$step" > "$work/proposed"
cmp "$work/b" "$work/proposed"

# A request is bound to this version but cannot supply additional grants.
printf 'Remove the redundant guard.\n(write advance body)\n' > "$work/request"
noted=$(task '(write plan_write body)' | "$tool" issue "$planner" --request "$work/request")
test "$noted" != "$guard"
tail -n +2 "$APACE_TASK_DIR/$noted" | cmp - "$work/request"
proposal "$noted" "$a" | "$tool" propose "$planner" "$noted" > "$work/proposed"
cmp "$work/a" "$work/proposed"
proposal "$noted" '(set advance (body none))' | reject 'outside' propose "$planner" "$noted"
proposal "$guard" "$a" | reject 'mismatched task' propose "$planner" "$noted"

# Permission to write both sides says nothing about their joint correctness.
both=$(task "(write $helper body contract) (write plan_write body)" | "$tool" issue "$planner")
proposal "$both" "$a $b" | "$tool" propose "$planner" "$both" > "$work/proposed"
cmp "$work/ab" "$work/proposed"
proposal "$guard" "$a $b" | reject 'outside the issued task scope' propose "$planner" "$guard"
proposal "$guard" "(set $helper (label advance))" | reject 'outside' propose "$planner" "$guard"
grep -Fq 'change:2:' "$work/error"
proposal "$guard" '(set plan_write (export plan_write))' | reject 'outside' propose "$planner" "$guard"
proposal "$guard" '(add (fn extra (export) (contract (in) (out bool) (require true) (ensure true)) (body true)))' |
    reject 'outside' propose "$planner" "$guard"
proposal "$guard" "$a (set $caller (body none))" | reject 'Duplicate' propose "$planner" "$guard"
proposal "$guard" '(set plan_write (body (call missing)))' | reject 'Unknown definition' propose "$planner" "$guard"
proposal "$guard" '(write advance body)' | reject 'Expected (change' propose "$planner" "$guard"
proposal "$guard" '' | reject 'Expected (change' propose "$planner" "$guard"
proposal "$guard" "$a" | reject 'mismatched task' propose "$planner" "$both"
printf '(change %s %s)' "$rev" "$a" | reject 'mismatched task' propose "$planner" "$guard"
printf '(change stale (task %s) %s)' "$guard" "$a" | reject 'Stale snapshot' propose "$planner" "$guard"
proposal "$guard" "$a" | reject 'Stale snapshot' propose "$work/a" "$guard"
reject 'Stale snapshot' focus "$work/a" plan_write "$guard"
task '(write plan_write body)' | reject 'Stale snapshot' issue "$work/a"
task '(write absent body)' | reject 'Unknown definition' issue "$planner"
task "(write advance contract) (write $helper contract)" | reject 'Grant each' issue "$planner"
task '(write plan_write export)' | reject 'Grant each' issue "$planner"
task '(write plan_write shape)' | reject 'Grant each' issue "$planner"
task '(write plan_write body)' | sed 's/develop/strict/' | reject 'Develop' issue "$planner"
task '(write plan_write body)' | sed 's/exports/exports contract/' | reject 'exact' issue "$planner"
task '(write plan_write body)' | sed 's/ (preserve exports)//' | reject 'Expected a task' issue "$planner"
task '(write plan_write body)' | sed 's/$/ (write advance body)/' | reject 'Expected a task' issue "$planner"
{ proposal "$guard" "$a"; printf '\000'; proposal "$step" "$b"; } |
    reject 'Expected (apace' propose "$planner" "$guard"

# Resolve to the base ID even when a proposal changes the label. An
# ambiguous spelling must never grant access to either definition by accident.
rename=$(task '(write advance label body)' | "$tool" issue "$planner")
proposal "$rename" '(set advance (label plan_write)) (set advance (body none))' |
    "$tool" propose "$planner" "$rename" > "$work/ambiguous"
grep -Fq "(fn $helper (label plan_write)" "$work/ambiguous"
grep -Fq '(body none)' "$work/ambiguous"
old_rev=$rev
rev=$(snapshot "$work/ambiguous")
task '(write plan_write body)' | reject 'Ambiguous label' issue "$work/ambiguous"
by_id=$(task "(write $helper body)" | "$tool" issue "$work/ambiguous")
"$tool" focus "$work/ambiguous" "$helper" "$by_id" > "$work/scoped"
grep -Fq "(write $helper body)" "$work/scoped"
proposal "$by_id" "(set $caller (body none))" | reject 'outside' propose "$work/ambiguous" "$by_id"
rev=$old_rev

# Verification accepts only the requested behavior. Scope-only proposals
# can still be inspected and repaired under the same issued version.
proposal "$guard" "$a" | "$tool" verify "$planner" "$guard" > "$work/verified" 2> "$work/decision"
cmp "$plans/a.apace" "$work/verified"
grep -Fxq 'established exact 8421376 8421376' "$work/decision"
proposal "$both" "$a $b" | reject 'refuted call_require' verify "$planner" "$both"
bug=verification/tests/changed.apace
rev=$(snapshot "$bug")
repair='(replace plan_write (when (eq (sum sent count) size)) (expect (some size)))'
extension='(extend plan_write (when (gt sent size)) (expect none))'
fix_task() {
    printf '(task fix (base %s) (mode develop) (write plan_write contract body) (preserve exports) %s)\n' "$rev" "$1"
}
fix=$(fix_task "$repair" | "$tool" issue "$bug")
grep -Fq "(replace $caller (when (eq (sum sent count) size)) (expect (some size)))" "$APACE_TASK_DIR/$fix"
"$tool" focus "$bug" plan_write "$fix" > "$work/focus"
grep -Fq "$repair" "$work/focus"
fix_task "$repair $repair" | reject 'Two cases' issue "$bug"
fix_task '(replace plan_write (when false) (expect none))' | reject 'no inputs' issue "$bug"
fix_task '(extend plan_write (when true) (expect none))' | reject 'Use replace' issue "$bug"
fix_task '(replace advance (when true) (expect none))' | reject 'exported' issue "$bug"
fix_task '(replace plan_write (when true))' | reject 'when and expect' issue "$bug"
fix_task '(replace plan_write (when true) (expect result))' | reject 'invalid expression' issue "$bug"
fix_task '(replace plan_write (when (gt count (sub size sent))) (expect none))' |
    reject 'failed on input (0, 1, 0)' issue "$bug"
# Even a valid case cannot be issued after a partial sweep.
expensive=$(awk 'BEGIN {
    e = "(eq (sum sent count) size)"
    for (i = 0; i < 200; i++) e = "(not " e ")"
    print e
}')
fix_task "(replace plan_write (when $expensive) (expect (some size)))" |
    reject 'unknown check_limit' issue "$bug"

# Both code and contract agree on the wrong answer at just one input.
repair_parts() {
    printf '(set plan_write (contract (in (size u8) (sent u8) (count u8))
      (out (option u8)) (require (le sent size))
      (ensure (eq result (if %s none (if (le (sum sent count) size) (some (add sent count)) none))))))
      (set plan_write (body (if %s none (call step size sent count))))' "$1" "$1"
}
partial=$(repair_parts '(and (eq size 6) (and (eq sent 6) (eq count 0)))')
proposal "$fix" "$partial" | "$tool" propose "$bug" "$fix" > "$work/partial"
proposal "$fix" "$partial" | reject 'input (6, 6, 0), expected some(6) but got none' verify "$bug" "$fix"
extra=$(repair_parts '(and (eq size 6) (and (eq sent 3) (eq count 2)))')
proposal "$fix" "$extra" | reject 'refuted result 6 3 2' verify "$bug" "$fix"
correct='(set plan_write (contract (in (size u8) (sent u8) (count u8))
    (out (option u8)) (require (le sent size))
    (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))
    (set plan_write (body (call step size sent count)))'
proposal "$fix" "$correct" | "$tool" verify "$bug" "$fix" > "$work/verified" 2> "$work/decision"
cmp "$plans/a.apace" "$work/verified"
grep -Fxq 'established repair 32896 0 32896' "$work/decision"
# Comparing two fixed files is independent of the task decision. The same
# inputs, checker and task must reproduce the same report.
"$tool" diff "$bug" "$work/verified" > "$work/report"
grep -Fq '32,896 inputs (sent + count = size)' "$work/report"
grep -Fq 'none -> some(size)' "$work/report"
grep -Fq '8,388,480 admitted inputs are unchanged.' "$work/report"
"$tool" diff "$bug" - --json < "$work/verified" > "$work/report"
grep -Fq "\"base\":\"$rev\",\"draft\":\"$(snapshot "$work/verified")\"" "$work/report"
grep -Fq '"returned":{"coverage":"complete","inputs":32896,"when":"sent + count = size"' "$work/report"
"$tool" diff - "$work/verified" --json < "$bug" > "$work/repeat"
cmp "$work/report" "$work/repeat"
proposal "$fix" "$correct" | "$tool" diff "$bug" --task "$fix" --json > "$work/scoped"
grep -Fq "\"task\":\"$fix\",\"decision\":\"established repair 32896 0 32896\"" "$work/scoped"
test "$(cut -d '"' -f 6 "$work/report")" != "$(cut -d '"' -f 6 "$work/scoped")"
status=0
proposal "$fix" "$partial" | "$tool" diff "$bug" --task "$fix" --json > "$work/scoped" || status=$?
test "$status" = 1
grep -Fq '"decision":"refuted expected 6 6 0 ' "$work/scoped"
grep -Fq '"returned":{"coverage":"complete","inputs":32895,"when":null' "$work/scoped"
proposal "$fix" "$correct (set advance (body none))" | reject 'outside' diff "$bug" --task "$fix"
proposal "$fix" "$correct" | reject 'Stale snapshot' diff "$planner" --task "$fix"

"$tool" diff "$planner" verification/tests/weaker.apace --json > "$work/report"
grep -Fq '"added":{"coverage":"complete","inputs":8421376,"pairs":2155872256' "$work/report"
grep -Fq '"before":"some(0)","after":"some(0)","result":"none"' "$work/report"
grep -Fq '"returned":{"coverage":"complete","inputs":0}' "$work/report"
# 256 additional choices for every triple exceed a 32-bit pair count.
sed '2s/(ensure (eq result .* (body /(ensure true)) (body /' "$plans/extended.apace" > "$work/any"
"$tool" diff "$plans/extended.apace" "$work/any" --json > "$work/report"
grep -Fq '"added":{"coverage":"complete","inputs":16777216,"pairs":4294967296' "$work/report"
"$tool" diff "$planner" "$plans/b.apace" --json > "$work/report"
grep -Fq '"changed":0' "$work/report"
grep -Fq "\"affected_callers\":[{\"id\":\"$caller\",\"before\":\"plan_write\",\"after\":\"plan_write\"}]" "$work/report"
status=0
"$tool" diff "$planner" "$plans/ab.apace" --json > "$work/report" || status=$?
test "$status" = 1
grep -Fq '"coverage":"unknown","diagnostic":"refuted call_require 0 0 1 ' "$work/report"
if grep -q '"findings"' "$work/report"; then exit 1; fi
status=0
printf '%50000s' ' ' | "$tool" diff "$planner" - --json > "$work/report" || status=$?
test "$status" = 1
grep -Fq '"coverage":"unknown","diagnostic":"unknown input_limit 32767"' "$work/report"
# Scoped comparisons still need both machine-readable outcomes even when
# the submitted program will not fit through the native stream adapter.
{ cat "$planner"; printf '%50000s' ' '; } > "$work/padded"
prior=$rev
rev=$(snapshot "$work/padded")
padded_task=$(task '(write plan_write body)' | "$tool" issue "$work/padded")
status=0
proposal "$padded_task" "$a" | "$tool" diff "$work/padded" --task "$padded_task" --json > "$work/report" || status=$?
test "$status" = 1
grep -Fq '"decision":"unknown input_limit 32768","diagnostic":"unknown input_limit 32767"' "$work/report"
proposal "$padded_task" "$a" | reject 'unknown input_limit' verify "$work/padded" "$padded_task"
rev=$prior
awk 'NR == 2 {
    e = "(le sent size)"
    for (i = 0; i < 200; i++) e = "(not " e ")"
    sub(/\(le sent size\)/, e)
} {print}' "$bug" > "$work/costly"
status=0
"$tool" diff "$planner" "$work/costly" --json > "$work/report" || status=$?
test "$status" = 1
grep -Fq '"gained":{"coverage":"unknown","witnessed_inputs":0}' "$work/report"
grep -Fq '"returned":{"coverage":"partial","witnessed_inputs":' "$work/report"
if grep -q '"changed":' "$work/report"; then exit 1; fi

# Input positions in the issued task survive even a swap of argument names.
proposal "$fix" "$correct" | sed 's/size/temp/g; s/count/size/g; s/temp/count/g' |
    "$tool" verify "$bug" "$fix" > "$work/renamed" 2> "$work/decision"
grep -Fq '(in (count u8) (sent u8) (size u8))' "$work/renamed"
grep -Fxq 'established repair 32896 0 32896' "$work/decision"
proposal "$fix" "$correct (set advance (body none))" | reject 'outside' verify "$bug" "$fix"
proposal "$fix" "$correct" | reject 'Stale snapshot' verify "$planner" "$fix"
proposal "$fix" "$correct $extension" | reject 'Expected (change' verify "$bug" "$fix"
printf '%s\n' "$repair" > "$work/request"
plain=$(fix_task '' | "$tool" issue "$bug" --request "$work/request")
proposal "$plain" "$correct" | reject 'refuted result' verify "$bug" "$plain"
proposal "$plain" "$correct" | reject 'mismatched task' verify "$bug" "$fix"

expanded='(set plan_write (contract (in (size u8) (sent u8) (count u8))
    (out (option u8)) (require true)
    (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))
    (set plan_write (body (if (gt sent size) none (call step size sent count))))'
combined=$(fix_task "$repair $extension" | "$tool" issue "$bug")
test "$combined" != "$fix"
proposal "$combined" "$correct" | reject 'refuted domain' verify "$bug" "$combined"
proposal "$combined" "$expanded" | "$tool" verify "$bug" "$combined" > "$work/verified" 2> "$work/decision"
cmp "$plans/extended.apace" "$work/verified"
grep -Fxq 'established repair 32896 8355840 8388736' "$work/decision"
rev=$old_rev
fix_task "$repair" | reject 'already holds' issue "$planner"

# A corrupt or missing record cannot supply authority, even on a retry.
cp "$APACE_TASK_DIR/$both" "$APACE_TASK_DIR/$guard"
proposal "$guard" "$b" | reject 'stored task has changed' propose "$planner" "$guard"
task '(write plan_write body)' | reject 'Cannot store' issue "$planner"
rm "$APACE_TASK_DIR/$guard"
reject 'Unknown task' focus "$planner" plan_write "$guard"
test "$(snapshot "$planner")" = "$rev"

# A rejected request must produce no draft, even if an earlier replacement was valid.
printf '(change %s %s %s)' "$rev" "$a" "$a" | reject 'Duplicate or invalid' change "$plans/base.apace"
printf '(change %s %s (set absent (body 0)))' "$rev" "$a" | reject 'Unknown definition' change "$plans/base.apace"
printf '(change %s (set exchange (body 1 2)))' "$old" | reject 'exactly one' change "$src"
printf '(change %s (set exchange (body (call missing))))' "$old" | reject 'Unknown definition' change "$src"
printf '(change %s (set exchange (body (use x exchange) (use x exchange) 0)))' "$old" | reject 'Duplicate local' change "$src"
printf '(change %s (set exchange (body src))) extra' "$old" | reject 'Expected (change' change "$src"
printf '(apace 0)\n(fn @0)' | reject ':2:5: Invalid token' canon -
printf '(apace 0)\n(' | reject ':2:1: Unmatched' format -
printf '(apace 0)\n()' | reject 'Malformed definition' canon -

# Compiler positions are in canonical bytes. Keep the suggestion and caret
# aligned with the original multiline input, including a second parameter.
cat > "$work/name" <<'EOF'
(apace 0)
(fn @00000000000000000000000000000001
  (label start)
  (export run)
  (contract (in (src (array u8 1)) (n u32))
    (out (pair u8 (pair (array u8 1) u32)))
    (require true) (ensure true))
  (body (let issue
    0 (pair issue (pair src n)))))
EOF
reject ':8:14: "issue" is reserved.' check "$work/name"
grep -Fxq '             ^' "$work/error"
sed 's/issue/div/g' "$work/name" > "$work/contextual"
"$tool" check "$work/contextual"
sed 's/(n u32)/(resume u32)/' "$work/contextual" > "$work/bad-name"
reject ':5:37: "resume" is reserved.' build "$work/bad-name" "$work/unused-build"
test ! -e "$work/unused-build"
long=$(awk 'BEGIN {for (i=0; i<129; ++i) printf "a"}')
sed "s/label start/label $long/" "$work/contextual" | reject 'at most 128 bytes' check -
for n in 01 256 4294967296; do
    case $n in
        01) expr='(u8 01)'; hint='Remove leading zeros' ;;
        256) expr='(u8 256)'; hint='u8 literal cannot exceed 255' ;;
        *) expr='(u32 4294967296)'; hint='u32 literal cannot exceed 4294967295' ;;
    esac
    sed "s/0 (pair div/$expr (pair div/" "$work/contextual" | reject "$hint" check -
done
sed 's/(body (let div/(body (if true false)))/' "$work/contextual" | head -n 8 |
    reject 'Malformed expression' check -
cat "$src" > "$work/twice"
tail -n 1 "$src" >> "$work/twice"
reject 'Duplicate definition ID' canon "$work/twice"
sed 's/(use flip [^)]*) //' "$src" | reject 'Unbound call' canon -
sed 's/(call invert entry)/(call cell entry)/' apps/author/tests/flip.draft | reject 'must be a function' init -
sed 's/\$cell/\$main/g' apps/author/tests/flip.draft | reject 'record type' init -

# The small reader accepts requests of at most 65,524 bytes. Include
# the complete header and NUL separator, then cross that bound by one.
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
if [ -x "$bin/author-small" ]; then
    printf '(c s%064d _ label use body focus index ())\n' 0 > "$work/header"
    src=docs/fixtures/reverse.apace
    pad=$((65524 - 1 - $(wc -c < "$work/header") - $(wc -c < "$src")))
    { cat "$src"; printf '%*s' "$pad" ''; } > "$work/padded"
    { cat "$work/header" "$work/padded"; printf '\000'; } > "$work/request"
    for reader in author author-small; do
        "$bin/$reader" < "$work/request" > "$work/canonical"
        cmp "$src" "$work/canonical"
    done
    printf ' ' >> "$work/padded"
    "$tool" canon "$work/padded" > "$work/canonical"
    cmp "$src" "$work/canonical"
fi

# Fill every slot with IDs sharing a long prefix, in reverse order. The
# lowest ID requires the eleventh comparison. Equal labels still need IDs
# in a focus, including when three definitions have the same label.
awk 'BEGIN {
    print "(apace 0)"
    for (i=1024; i>=1; i--) {
        name = i == 1 || i == 512 || i == 1024 ? "shared" : "item" i
        body = "0"
        if (i == 2)
            body = sprintf("(use low @%032x) (use mid @%032x) (use high @%032x) (use other @%032x) (call low)", 1, 512, 1024, 1023)
        printf "(fn @%032x (label %s) (export) (contract (in) (out u8) (require true) (ensure true)) (body %s))\n", i, name, body
    }
}' > "$work/reverse"
awk 'NR == 1 { print; next } { row[NR] = $0 }
    END { for (i=NR; i>1; i--) print row[i] }' "$work/reverse" > "$work/ordered"
"$tool" canon "$work/reverse" > "$work/actual"
cmp "$work/ordered" "$work/actual"
"$tool" focus "$work/reverse" item2 > "$work/focus"
grep -Fq '(use low @00000000000000000000000000000001)' "$work/focus"
grep -Fq '(use mid @00000000000000000000000000000200)' "$work/focus"
grep -Fq '(use high @00000000000000000000000000000400)' "$work/focus"
grep -Fq '(use other item1023)' "$work/focus"
reject 'Ambiguous label' focus "$work/reverse" shared
sed 's/(use low @00000000000000000000000000000001)/(use low @00000000000000000000000000000000)/' \
    "$work/reverse" | reject 'Unknown definition' list -
sed '$s/^[(]fn @00000000000000000000000000000001/(fn @00000000000000000000000000000400/' \
    "$work/reverse" | reject 'Duplicate definition ID' canon -

# With its 13 metadata tokens, canon consumes exactly 524,276 tokens.
# Each full row contributes 541. Trim 44 from the final row.
awk 'BEGIN {
    print "(apace 0)"
    expr = "0"
    for (i=0; i<7; i++) expr = "(bor " expr " " expr ")"
    for (i=1; i<=969; i++) {
        if (i==969) {
            for (j=0; j<10; j++) sub(/\(bor 0 0\)/, "0", expr)
            for (j=0; j<4; j++) sub(/\(bor 0 0\)/, "(bnot 0)", expr)
        }
        printf "(fn @%032x (label item%d) (export) (contract (in) (out u8) (require true) (ensure true)) (body %s))\n", i, i, expr
    }
    print "(fn @ffffffffffffffffffffffffffffffff (label main) (export run) (contract (in (data (array u8 0)) (used u32)) (out (pair u8 (pair (array u8 0) u32))) (require true) (ensure true)) (body (pair 0 (pair (fill u8 0 0) (u32 0)))))"
}' > "$work/limit"
"$tool" format "$work/limit" > "$work/pretty"
"$tool" canon "$work/pretty" > "$work/roundtrip"
cmp "$work/limit" "$work/roundtrip"
sed 's/(bnot 0)/(bor 0 0)/' "$work/limit" | reject 'Authoring capacity exceeded' canon -

# Cross the former token limit while remaining within compiler B's
# source limit. Exercise edits, inferred bindings and named record types.
awk 'NR<=251 || /\(label main\)/' "$work/limit" > "$work/large"
rev=$(snapshot "$work/large")
"$tool" change "$work/large" > "$work/draft" <<HERE
(change $rev
  (set item250 (body (call item1)))
  (add (type row (shape (record (n u8)))))
  (add (fn read_row (export)
    (contract (in (x \$row)) (out u8) (require true) (ensure true))
    (body (field x n)))))
HERE
"$tool" check "$work/draft"
"$tool" focus "$work/draft" read_row > "$work/focus"
grep -Fq '(in (x $row))' "$work/focus"
"$tool" callers "$work/draft" item1 > "$work/callers"
grep -Fq '(direct item250 @' "$work/callers"
# Declarations are shared with C. A named draft can mix a record reference,
# a quoted byte literal and a length-dependent helper in the same program.
sizes=apps/author/tests/sizes.draft
"$tool" init "$sizes" > "$work/sizes.apace"
if grep -Eq '\((const|template|of) ' "$work/sizes.apace"; then exit 1; fi
"$tool" build "$work/sizes.apace" "$work/sizes"
"$work/sizes" < /dev/null > "$work/actual"
printf 'X' > "$work/expected"
cmp "$work/expected" "$work/actual"
sed 's/(of read_byte (const count))/(of missing (const count))/' "$sizes" | reject 'Unknown template' init -
sed 's/const count u32/const count u8/' "$sizes" | reject 'Expected u32' init -
sed 's/const count u32/const read_byte u32/' "$sizes" | reject 'Duplicate constant' init -
"$tool" canon compiler/c/tests/sizes.apace > "$work/instances"
"$tool" check "$work/instances"

# Check a real packet size, two meanings for the same offset, and the
# full native result. No declarations or getter functions survive init.
layout=apps/author/tests/layout.draft
"$tool" init "$layout" > "$work/layout.apace"
test "$(wc -l < "$work/layout.apace")" -eq 2
if grep -Eq '\((const|layout|call|use|byte_at|byte_put|offset|width|size_of) ' "$work/layout.apace"; then exit 1; fi
"$tool" build "$work/layout.apace" "$work/layout"
"$work/layout" < /dev/null > "$work/packet"
awk 'BEGIN {for (i=0;i<488;i++) printf "%c",(i==485?37:(i==487?1:0))}' > "$work/expected"
cmp "$work/expected" "$work/packet"
sed 's/(action 485 1)/(action 486 1)/' "$layout" | reject 'overlap' init -
sed 's/(retry (const last) 1)/(retry (const last) 2)/' "$layout" | reject 'outside its layout' init -
sed 's/(event_id 301 32)/(event_id 301 0)/' "$layout" | reject 'empty' init -
sed 's/byte_put event action src 0/byte_put event action src 1/' "$layout" | reject 'Byte outside field' init -
sed 's/byte_put event action/byte_put event missing/' "$layout" | reject 'Unknown field' init -
sed 's/action_code u8 37/action_code u8 256/' "$layout" | reject 'out of range for u8' init -
sed 's/last u32 487/last u32 4294967295/' "$layout" | reject 'out of range for u32' init -
sed 's/last u32 487/last u32 (const packet_size)/' "$layout" | reject 'Circular constant' init -
sed 's/last u32 487/last u32 (const absent)/' "$layout" | reject 'Unknown constant' init -
sed 's/array u8 (const packet_size)/array u8 (const action_code)/' "$layout" | reject 'Expected u32' init -
sed 's/(src (array u8 (size_of event)))/(src (array u8 487))/' "$layout" > "$work/wrong.draft"
"$tool" init "$work/wrong.draft" > "$work/wrong.apace"
if "$tool" check "$work/wrong.apace" > /dev/null 2>&1; then exit 1; fi
apps/author/tests/bytes.sh
apps/author/tests/diagnose.sh
apps/author/tests/select.sh
apps/author/tests/project.sh
echo "Authoring tests passed."
