#!/bin/sh
# Try a refactor on the current source. The proposal and the result must
# separately preserve all the functions each one affects.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
usage() { echo 'Usage: apace-author reconcile [--preserve] BASE HEAD DRAFT' >&2; exit 2; }
mode=
if [ "${1:-}" = --preserve ]; then mode=--preserve; shift; fi
[ "$#" = 3 ] || usage
stdin=0
for path do
    if [ "$path" = - ]; then
        [ "$stdin" = 0 ] || usage
        stdin=1
    fi
done
a=$here/../../apps/author/apace-author
bin=${APACE_AUTHOR_BUILD:-"$here/../../apps/author/.build"}
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-reconcile.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cp "$bin/author" "$bin/compiler" "$bin/scalar" "$work/"
if [ -x "$bin/byte-expand" ]; then cp "$bin/byte-expand" "$bin/byte-origin" "$work/"; fi
export APACE_AUTHOR_BUILD="$work"
copy_source() {
    if [ "$1" = - ]; then cat; else cat < "$1"; fi > "$work/$2"
    "$a" canon "$work/$2" > "$work/$2.canon"
}
copy_source "$1" base
copy_source "$2" head
copy_source "$3" draft
compare() {
    if "$here/impact.sh" ${mode:+"$mode"} "$work/$1.canon" "$work/$2.canon" > "$work/report"; then
        printf '%s  ' "$3" >&2
        head -n 1 "$work/report" >&2
    else
        echo "$3  Cannot establish preservation." >&2
        cat "$work/report" >&2
        exit 1
    fi
}
compare base draft 'Original proposal.'
# The native merge pairs existing IDs. For an approved extraction give
# it identical copies of the new private helper on all three sides.
# Keep the actual base and head intact for both behavioral checks.
merge_base=$work/base.canon
merge_head=$work/head.canon
if [ -n "$mode" ]; then
    awk 'NR==FNR { old[$2]=1; next } !($2 in old)' "$merge_base" "$work/draft.canon" > "$work/additions"
    if [ -s "$work/additions" ]; then
        awk 'NR==FNR { added[$2]=$0; next }
            $2 in added {
                if ($0 != added[$2]) {
                    print "Conflict. New helper ID already in use at the head.", $2 > "/dev/stderr"
                    exit 1
                }
                delete added[$2]
            }
            END { for (id in added) print added[id] }
        ' "$work/additions" "$merge_head" > "$work/missing"
        cat "$merge_base" "$work/additions" > "$work/before"
        cat "$merge_head" "$work/missing" > "$work/after"
        merge_base=$work/merge-base
        merge_head=$work/merge-head
        "$a" canon "$work/before" > "$merge_base"
        "$a" canon "$work/after" > "$merge_head"
    fi
fi
# The author reads three complete canonical programs. Its token positions
# name parts of the same source, even if the order of declarations changed.
printf '(q _ _ label use body focus index ())\n' > "$work/header"
{
    cat "$work/header" "$merge_base"
    printf '\000'
    cat "$work/draft.canon"
    printf '\000'
    cat "$merge_head"
} > "$work/join"
"$work/author" < "$work/join" > "$work/result.canon" 2> "$work/error" || {
    rc=$?
    if [ "$rc" = 64 ]; then echo 'The combined sources exceed 4 MiB.' >&2; exit 1; fi
    set -- $(od -An -v -tu1 "$work/error")
    if [ "$rc" != 1 ] || [ "$#" != 4 ]; then echo 'Could not reconcile the sources.' >&2; exit 1; fi
    case $1 in
        2) echo 'Authoring capacity exceeded.' >&2 ;;
        26|28)
            offset=$(( $2 + 256 * $3 + 65536 * $4 - $(wc -c < "$work/header") ))
            awk -v p="$offset" -v code="$1" '
                p > length($0) { p -= length($0) + 1; next }
                {
                    label=substr($4, 1, length($4)-1)
                    if (code == 28) reason="The target was removed or its kind or export changed."
                    else reason="The same part was edited differently."
                    printf "Conflict in %s %s. %s\n", label, $2, reason
                    exit
                }
            ' "$merge_base" >&2 ;;
        *) echo 'Could not reconcile the sources.' >&2 ;;
    esac
    exit 1
}
# Reuse only the successful comparison of this exact pair. Always run
# the merge above. A different head can introduce a new caller.
if cmp -s "$work/base.canon" "$work/head.canon" &&
   cmp -s "$work/draft.canon" "$work/result.canon"; then
    printf 'Combined draft.  ' >&2
    head -n 1 "$work/report" >&2
else
    compare head result 'Combined draft.'
fi
cat "$work/result.canon"
