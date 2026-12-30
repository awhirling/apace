#!/bin/sh
set -eu
umask 077
export LC_ALL=C
bin=${1:?supply the directory containing check}
plans=verification/fixtures
src=$plans/shared.apace
tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-graph.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
root=@027378efb0544b6e8ab934f4ae56f098
leaf=@5437a6b4c7da4297a4812cd11e503825
probe=@691ad62c5d3443c9b9c36a6100fe62ae
spare=@8042fded96374985bd73544ddcd82be5

# Two callers share one leaf. Move both ahead of and behind their target.
awk 'NR == 1 { print; next } { a[NR]=$0 } END { for (i=NR; i>1; i--) print a[i] }' \
    "$src" > "$tmp/moved"
{ cat "$plans/b.apace"; tail -n 2 "$src"; } > "$tmp/tight"
sed '4s/(call step size sent count)/(if (gt count (sub size sent)) none &)/' \
    "$src" > "$tmp/guard"
{ cat "$plans/b.apace"; tail -n 2 "$tmp/guard"; } > "$tmp/both"
sed "4s/$leaf/$spare/" "$src" > "$tmp/rebound"
sed '4s/(call step size sent count)/none/' "$tmp/rebound" > "$tmp/unused"
sed '5s/(body none)/(body (some 0))/' "$tmp/rebound" > "$tmp/changed"
sed '4s/(sent u8)/(other u8)/; 4s/(le sent size)/(le other size)/' \
    "$tmp/changed" > "$tmp/stale"
sed '5d' "$tmp/unused" > "$tmp/dangling"
sed "5s/$spare/$probe/" "$src" > "$tmp/duplicate"
sed "3s/(body /(body (use back $probe) /" "$src" > "$tmp/cycle"
sed "4s/$leaf/$probe/" "$src" > "$tmp/self"
sed "5s/(body none)/(body (use again $probe) (call again size sent count))/" \
    "$src" | sed '5s/(require true)/(require (le sent size))/' > "$tmp/deep"

session() { sh verification/session.sh "$bin" --graph "$@"; }
session "$src" "$tmp/moved" "$tmp/tight" "$tmp/guard" "$tmp/both" \
    "$tmp/unused" "$tmp/dangling" "$tmp/rebound" "$tmp/changed" "$tmp/stale" \
    "$tmp/duplicate" "$tmp/cycle" "$tmp/self" "$tmp/deep" "$tmp/changed" \
    "$plans/base.apace" > "$tmp/replies" 2> "$tmp/trace"

# Compare all source offsets, bindings, reverse sets and admitted counts
# against independently indexed snapshots. Ignore only the work history.
normalize() {
    sed -n "/^graph request=$1 /{s/^graph request=$1 //;s/ reused=[^ ]* check=[^ ]*//;p;}" "$2"
}
fresh() {
    session "$2" > "$tmp/one" 2> "$tmp/view"
    normalize 1 "$tmp/view" > "$tmp/fresh"
    normalize "$1" "$tmp/trace" > "$tmp/warm"
    test -s "$tmp/fresh"
    diff -u "$tmp/fresh" "$tmp/warm"
}
fresh 2 "$tmp/moved"
fresh 5 "$tmp/both"
fresh 9 "$tmp/changed"
fresh 16 "$plans/base.apace"
cat "$tmp/moved" "$tmp/tight" > "$tmp/pair"
"$bin/check" < "$tmp/pair" > "$tmp/reference"
sed -n '3p' "$tmp/replies" > "$tmp/failure"
diff -u "$tmp/reference" "$tmp/failure"
grep -Fx 'refuted call_require 0 0 1 1608 1951 5592320' "$tmp/failure" > /dev/null
test "$(grep -c '^established' "$tmp/replies")" = 10
test "$(grep -c '^invalid declaration' "$tmp/replies")" = 4
sed -n '10p' "$tmp/replies" | grep '^invalid expression ' > /dev/null

row() {
    if ! grep -E "^graph request=$1 id=$2 .*$3" "$tmp/trace" > /dev/null; then
        cat "$tmp/trace" >&2
        exit 1
    fi
}
row 1 "$leaf" "callers=$root,$probe "
row 2 "$leaf" "callers=$probe,$root reused=both check=reuse "
row 4 "$probe" 'reused=contract check=check-body '
row 5 "$probe" 'reused=both check=check-helper-dependency '
row 5 "$spare" 'reused=both check=reuse '
row 6 "$probe" "binds=$spare "
row 6 "$spare" 'callers=- '
row 8 "$spare" "callers=$probe "
row 8 "$leaf" "callers=$root "
row 9 "$probe" 'reused=both check=check-helper-dependency '
row 9 "$root" 'reused=both check=reuse '
row 14 "$probe" "callers=$spare "
row 15 "$probe" 'reused=contract check=check-body '
grep -Fx 'request=15 head=14 public=reuse helper=multiple' "$tmp/trace" > /dev/null
{ printf '6 3 3\n'; cat "$tmp/moved"; } | "$bin/evaluate" | grep -Fx 'some 6' > /dev/null

# Put a caller and an unused binding target beyond the low byte of both
# masks, then move that function to the first slot.
awk 'NR <= 3 {print}
     NR == 4 {caller=$0}
     NR == 5 {
         for (i=0; i<6; i++) {x=$0; sub(/8042/, "804" (i+2), x); print x}
         printf "%s", caller
     }' "$src" | sed "2s/(body /(body (use inspect $probe) /" > "$tmp/high"
{
    head -n 1 "$tmp/high"
    tail -n 1 "$tmp/high"
    printf '\r\n'
    sed -n '2,9p' "$tmp/high"
    printf '\n\n'
} > "$tmp/low"
{ cat "$plans/b.apace"; tail -n +4 "$tmp/high"; } > "$tmp/high-tight"
session "$tmp/high" "$tmp/high" "$tmp/low" "$tmp/high-tight" \
    > "$tmp/replies" 2> "$tmp/trace"
row 2 "$leaf" "callers=$root,$probe reused=both check=reuse "
row 3 "$leaf" "callers=$probe,$root reused=both check=reuse "
row 2 "$root" "binds=$leaf,$probe "
row 3 "$root" "binds=$probe,$leaf "
cat "$tmp/low" "$tmp/high-tight" | "$bin/check" > "$tmp/reference"
tail -n 1 "$tmp/replies" > "$tmp/failure"
diff -u "$tmp/reference" "$tmp/failure"
grep -Fx 'refuted call_require 0 0 1 2499 3850 5592320' "$tmp/failure" > /dev/null

# Corrupt and then remove the private index between live requests. Recovery
# must use the frozen snapshot even after its original path changes.
mkfifo "$tmp/in" "$tmp/out"
cp "$plans/base.apace" "$tmp/path"
TMPDIR="$tmp" sh verification/session.sh "$bin" < "$tmp/in" > "$tmp/out" 2> "$tmp/log" &
pid=$!
exec 3>"$tmp/in" 4<"$tmp/out"
request() {
    printf '%s\n' "$1" >&3
    IFS= read -r reply <&4
    test "$reply" = "$2"
}
request "$tmp/path" 'established 8421376 8421376'
cp "$plans/ab.apace" "$tmp/path"
set -- "$tmp"/apace-session.*/index
test "$#" = 1 && test -f "$1"
printf 'damaged' > "$1"
request "$plans/a.apace" 'established exact 8421376 8421376'
rm "$1"
request "$plans/ab.apace" 'refuted call_require 0 0 1 1120 954 5592320'
exec 3>&- 4<&-
wait "$pid"
test "$(grep -c 'index=rebuild' "$tmp/log")" = 2
printf 'Graph checks passed.\n'
