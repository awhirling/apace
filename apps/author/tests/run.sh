#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
tool=apps/author/apace-author
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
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
"$bin/compiler" < "$work/source" > "$work/image"
case $(uname -s) in
    Darwin)
        mv "$work/image" "$work/flip.o"
        xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$work/flip.o" -o "$work/image" ;;
esac
chmod 700 "$work/image"
printf A | "$work/image" > "$work/actual"
printf '\276' > "$work/expected"
cmp "$work/expected" "$work/actual"

# The binding from the old body wins even after a rename and the addition of a namesake.
src=docs/fixtures/reverse.apace
old=$(snapshot "$src")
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
cat "$src" > "$work/twice"
tail -n 1 "$src" >> "$work/twice"
reject 'Duplicate definition ID' canon "$work/twice"
sed 's/(use flip [^)]*) //' "$src" | reject 'Unbound call' canon -
sed 's/(call invert entry)/(call cell entry)/' apps/author/tests/flip.draft | reject 'must be a function' init -
sed 's/\$cell/\$main/g' apps/author/tests/flip.draft | reject 'record type' init -
echo "Authoring tests passed."
