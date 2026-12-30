#!/bin/sh
# Count repeated files per path, including when all paths share one object.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -x "$1" ]; then
    echo "Usage: $0 NATIVE_ACCORD" >&2
    exit 2
fi
ac=$1
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-assets.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
tree=$work/tree
db=$work/store
mkdir "$tree" "$db"
reject() {
    if "$ac" "$@" > "$work/out" 2> "$work/err"; then
        echo "Unexpected success for $1" >&2
        exit 1
    fi
    test ! -s "$work/out"
    test -s "$work/err"
}
put() { printf '%s\n' "$1" | "$ac" put "$db"; }
dd if=/dev/zero of="$tree/a" bs=1048576 count=16 2>/dev/null
printf '\000\377\200x' | dd of="$tree/a" bs=1 seek=16777212 conv=notrunc 2>/dev/null
for name in b c d; do cp "$tree/a" "$tree/$name"; done
chmod 700 "$tree/d"
printf x > "$tree/e"
set -- snapshot "$db" "$tree" --file d --file c --file b --file a
reject "$@" --file e
key=$("$ac" "$@")
file=$("$ac" key "$tree/a")
graph=$(put '(graph 0 (apace 0))')
rows="(file p61 plain $file) (file p62 plain $file) (file p63 plain $file) (file p64 executable $file)"
map=$(put "(files 0 $rows)")
test "$key" = "$(put "(snapshot 0 (graph $graph) (files $map))")"
"$ac" checkout "$db" "$key" "$work/recovered"
for name in a b c d; do cmp "$tree/$name" "$work/recovered/$name"; done
test -x "$work/recovered/d"
test ! -x "$work/recovered/a"

# A well-formed map can exceed the budget even if all its keys are valid.
extra=$(printf x | "$ac" put "$db")
too_many=$(put "(files 0 $rows (file p65 plain $extra))")
invalid=$(put "(snapshot 0 (graph $graph) (files $too_many))")
reject checkout "$db" "$invalid" "$work/partial"
test ! -e "$work/partial"
printf x >> "$tree/b"
reject snapshot "$db" "$tree" --file b
mv "$db/objects/$file" "$work/detached"
reject program "$db" "$key"
grep -Fq "$file" "$work/err"
mv "$work/detached" "$db/objects/$file"

# A maximum-size binary checkpoint note is identical on disk and on stdin.
project=$("$ac" id)
empty=$("$ac" snapshot "$db" "$tree")
set -- checkpoint "$db" "$project" "$empty" --parent none --event "$("$ac" id)" --author "$("$ac" id)"
reject "$@" --note "$tree/b"
test "$("$ac" head "$db" "$project")" = none
"$ac" "$@" --note "$tree/a" > "$work/original"
"$ac" "$@" --note - < "$tree/a" > "$work/retry"
cmp "$work/original" "$work/retry"
mv "$db/objects/$file" "$work/note"
reject head "$db" "$project"
grep -Fq "$file" "$work/err"
reject verify-history "$db" "$project" --full
mv "$work/note" "$db/objects/$file"
test "$("$ac" head "$db" "$project")" != none
echo '16 MiB files and notes, 64 MiB project, repeated keys and overflow checks passed.'
