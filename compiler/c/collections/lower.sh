#!/bin/sh
# Installed in the process compiler's lib directory. Keep the proposed
# program private until C's linearity and allocation checks have succeeded.
set -eu
umask 077
export LC_ALL=C
lib=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
export APACE_AUTHOR_BUILD=$lib
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-collections.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
case $1 in
    ''|*[!0-9]*|0?*|?????????????*) echo 'Expected a decimal heap budget in bytes.' >&2; exit 2 ;;
esac
if [ "$1" -gt 511999999999 ]; then
    echo 'Heap budget exceeds the collection checker range.' >&2
    exit 2
fi
"$lib/apace-author" canon "$2" > "$work/source"
# Field limits increase when a push or store supplies a larger child.
# Repeat only when the newly discovered sizes change a row layout. Reads
# may feed writes to other tables. Each pass rebuilds its trace from scratch.
: > "$work/bounds"
while :; do
    : > "$work/updates"
    awk -v trace="$work/events" -v locations="$work/sites" -v budget="$1" \
        -v updates="$work/updates" \
        -f "$lib/forms.awk" -f "$lib/records.awk" -f "$lib/rows.awk" -f "$lib/lower.awk" \
        "$lib/library.apace" "$lib/runtime.apace" "$work/bounds" "$work/source" > "$work/definitions"
    [ -s "$work/updates" ] || break
    cat "$work/updates" >> "$work/bounds"
done
if [ "$(wc -c < "$work/events")" -gt 1048576 ]; then
    echo 'Collection check exceeds 1 MiB of ownership events.' >&2
    exit 1
fi
rc=0
"$lib/check-collections" < "$work/events" > "$work/result" 2> "$work/error" || rc=$?
if [ "$rc" = 0 ]; then
    test ! -s "$work/error"
    report=$work/result
elif [ "$rc" = 1 ]; then
    test ! -s "$work/result"
    report=$work/error
else
    echo "Collection checker stopped with status $rc." >&2
    exit 1
fi
limit=$1
set -- $(od -An -tu4 -v "$report")
if [ "$#" != 3 ] || [ "$(wc -c < "$report")" -ne 12 ]; then
    echo 'Incomplete collection check.' >&2
    exit 1
fi
bytes=$(($3 * 512))
if [ "$rc" != 0 ] || [ "$1" != 0 ]; then
    site=$(sed -n "$(($2 + 1))p" "$work/sites")
    case $1 in
        2) reason="Needs up to $bytes bytes of vector storage, above the $limit byte budget." ;;
        3) reason='Owner was already moved or discarded.' ;;
        4) reason='Return or discard the live owner on every path.' ;;
        5) reason='The branches or loop steps leave different owners live.' ;;
        6) reason='Cannot move or modify a borrowed vector or slice.' ;;
        7) reason='Too many simultaneous collection owners. The process supports 16.' ;;
        *) reason='Invalid ownership trace.' ;;
    esac
    echo "$site: $reason" >&2
    exit 1
fi
echo "Vector storage bound: $bytes bytes (budget $limit)." >&2
cat "$lib/library.apace" "$lib/runtime.apace" "$work/definitions" > "$work/records"
printf '(apace 0)\n'
sort -k2,2 "$work/records"
