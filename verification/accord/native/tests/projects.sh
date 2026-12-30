#!/bin/sh
# Exercise real Apace programs and the maximum definition count in a fresh store.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 3 ] || [ ! -x "$1" ] || [ ! -f "$2" ] || [ ! -x "$3/lib/apace-author" ]; then
    echo "Usage: $0 ACCORD CANONICAL_ACCORD PROCESS_TOOLS" >&2
    exit 2
fi
ac=$1
export APACE_AUTHOR_BUILD="$3/lib"
author=$3/lib/apace-author
repo=$(CDPATH='' cd -P "$(dirname "$0")/../../../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-programs.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
store=$work/store
mkdir "$store" "$work/tree"
i=0
round_trip() {
    i=$((i+1))
    cp "$1" "$work/tree/source"
    "$author" canon "$work/tree/source" > "$work/expected"
    snap=$("$ac" snapshot "$store" "$work/tree" --source source)
    "$ac" program "$store" "$snap" > "$work/actual"
    cmp "$work/expected" "$work/actual"
    "$ac" checkout "$store" "$snap" "$work/tree-$i"
    cmp "$work/tree/source" "$work/tree-$i/source"
}
round_trip "$repo/compiler/b.apace"
round_trip "$repo/apps/author/author.apace"
round_trip "$2"

# Include definitions with the same low digits, in descending ID order.
# The checkout preserves their order while program emits the sorted graph.
awk 'BEGIN {
    print "(apace 0)"
    for (i=1024;i>=1;i--)
        printf "(type @%08x%024d (label t%d) (shape (record (n u8))))\n", i, 0, i
}' > "$work/many"
round_trip "$work/many"
project=$("$ac" id)
"$ac" checkpoint "$store" "$project" "$snap" --parent none --event "$("$ac" id)" \
    --author "$("$ac" id)" > "$work/receipt"
"$ac" verify-history "$store" "$project" --full > "$work/report"
grep -Fq '"events":1,"revisions":1,"reused":0,"replayed":1' "$work/report"
printf '(type @ffffffffffffffffffffffffffffffff (label extra) (shape (record (n u8))))\n' >> "$work/tree/source"
if "$ac" snapshot "$store" "$work/tree" --source source > "$work/out" 2> "$work/err"; then
    echo 'Expected the definition limit to reject the extra type.' >&2
    exit 1
fi
test ! -s "$work/out" && test -s "$work/err" || exit 1
echo 'Compiler, author, Accord and 1,024-definition round trips passed.'
