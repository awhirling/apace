#!/bin/sh
# Compare only changed definitions and reverse dependencies, by stable ID.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-impact.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
a=apps/author/apace-author
src=verification/scalar/tests/impact.apace
draft=$work/draft
out=$work/out
"$a" focus "$src" low_bits > "$work/focus"
base=$(awk 'NR==1 {print $2}' "$work/focus")
change() { printf '(change %s %s)\n' "$base" "$1" | "$a" change "$src" > "$draft"; }
has() { grep -Fq "$1" "$out" || { cat "$out" >&2; exit 1; }; }
reject() {
    rc=0
    "$a" impact "$@" > "$out" 2> "$work/err" || rc=$?
    test "$rc" = 1
}
counts() { has "\"established\":$1,\"refuted\":$2,\"unknown\":$3,\"definitions\":["; }

# Mixed results, including one unchanged answer set and a masked bit.
change '(set low_bits (body (band n 31)))'
reject "$src" "$draft" --json
counts 1 3 0
has '"input":[16, true],"before":false,"after":true'
has '"returned":128,'
has '"returned":8,'
if grep -Eq '"label":"(unused|main)"' "$out"; then exit 1; fi
cp "$out" "$work/report"
reject - "$draft" --json < "$src"
cmp "$work/report" "$out"
reject "$src" - --json < "$draft"
cmp "$work/report" "$out"
reject "$src" "$draft"
has 'Answers changed  128'
has 'Example  (16, true)  false -> true'

# A second edit removes a call. The old dependency is still considered.
change '(set low_bits (body (band n 31))) (set selected (body (gt (band n 15) 0)))'
reject "$src" "$draft" --json
counts 3 1 0
has '"label":"selected","role":"edited"'
has '"label":"enabled","role":"dependent"'

# A cosmetic change and an equivalent rewrite both have complete coverage.
change '(set low_bits (label mask)) (set low_bits (body (rem n 16)))'
"$a" impact "$src" "$draft" --json > "$out"
counts 4 0 0
has '"label":"mask","role":"edited"'
"$a" canon "$src" > "$draft"
"$a" impact "$src" "$draft" --json > "$out"
counts 0 0 0

# The invalid helper refutes its own contract. Its callers lack a verdict.
change '(set low_bits (body (add n 1)))'
# A failed helper can be shared by several callers. The nested report
# still needs this caller's ID and the failing side's exact evidence.
for side in draft base; do
    if [ "$side" = draft ]; then set -- "$src" "$draft"; else set -- "$draft" "$src"; fi
    reject "$@" --json
    counts 0 1 3
    has '"reason":"body_fault"'
    has '"input":[255]'
    has "\"reason\":\"helper\",\"side\":\"$side\""
    for caller in enabled selected odd; do
        rc=0
        "$a" scalar "$1" "$caller" "$2" --json > "$work/single" || rc=$?
        test "$rc" = 1
        has "\"result\":$(cat "$work/single")}"
    done
done

# IDs are never paired by label. Missing functions and record definitions
# cannot be proved equivalent. Follow record references as well as calls.
change '(add (fn helper (export) (contract (in (x u8)) (out u8) (require true) (ensure true)) (body (band x 15))))
    (set low_bits (body (call helper n)))'
reject "$src" "$draft" --json
counts 4 0 1
has '"reason":"new_definition"'
"$a" impact --preserve "$src" "$draft" --json > "$out"
counts 2 0 0
has '"preserved":3'
has '"label":"helper","role":"extracted"'
cp "$draft" "$work/extracted"
reject "$draft" "$src" --json
counts 4 0 1
has '"reason":"removed_definition"'
# A matching result at the call site cannot excuse a helper fault outside
# the caller's range. It must hold over the helper's own domain.
change '(add (fn helper (export) (contract (in (x u8)) (out u8) (require true) (ensure true))
    (body (if (le x 15) x (add x 1))))) (set low_bits (body (call helper (band n 15))))'
reject --preserve "$src" "$draft" --json
has '"reason":"body_fault"'
has '"input":[255]'
change '(add (fn unused_helper (export) (contract (in (x u8)) (out u8) (require true) (ensure true)) (body x)))'
reject --preserve "$src" "$draft" --json
has '"reason":"new_definition"'
# Duplicate display labels leave ID references intact. Retargeting a use
# behind the same alias is a semantic change, even with a simultaneous rename.
change '(set low_bits (label odd))'
"$a" impact --preserve "$src" "$draft" --json > "$out"
counts 0 0 0
has '"preserved":4'
has '"basis":"label"'
"$a" reconcile --preserve "$src" "$draft" "$work/extracted" > "$work/merged"
grep -Fq '(label helper)' "$work/merged"
test "$(grep -c '(label odd)' "$work/merged")" = 2
sed '/(label helper)/s/(label helper)/(label conflict)/' "$work/extracted" > "$work/collision"
if "$a" reconcile --preserve "$src" "$work/collision" "$work/extracted" > "$out" 2> "$work/err"; then exit 1; fi
test ! -s "$out"
grep -Fq 'New helper ID already in use' "$work/err"
change '(set selected (label odd)) (set selected (body (use mask unused) (gt (call mask n) 0)))'
reject --preserve "$src" "$draft" --json
has '"reason":"returned"'
has '"input":[128],"before":false,"after":true'
# ID 1 is only reserved together with the complete system import.
for variant in mask equivalent; do
    verification/scalar/tests/callers.sh 4 "$variant" > "$work/$variant"
done
"$a" impact --preserve "$work/mask" "$work/equivalent" --json > "$out"
counts 1 0 0
has '"preserved":3'
cat docs/fixtures/reverse.apace compiler/process/import.apace > "$work/process"
reject --preserve "$work/process" "$work/process" --json
has '"reason":"process"'
table=compiler/fixtures/table.apace
"$a" focus "$table" entry > "$work/record"
printf '(change %s (set entry (label cell)))\n' "$(awk 'NR==1 {print $2}' "$work/record")" |
    "$a" change "$table" > "$draft"
reject "$table" "$draft" --json
has '"reason":"record"'
has '"label":"find","role":"dependent"'
has '"label":"main","role":"dependent"'
reject "$src" compiler/fixtures/cycle.apace --json
has '"reason":"invalid_program"'
if "$a" impact - - > "$out" 2> "$work/err"; then exit 1; fi
test ! -s "$out"
echo 'Impact reports covered edits, callers, unused aliases, record references and partial results.'
