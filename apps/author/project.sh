#!/bin/sh
# Pin one flat source tree. Keep filenames out of the source language and
# out of the reader's output. Drafts are checked before creating a destination.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
author=$here/apace-author
bin=${APACE_AUTHOR_BUILD:-"$here/.build"}
usage() {
    echo 'Usage: apace-author COMMAND DIR [--context FILE] [ARGS ...]' >&2
    echo '       apace-author change DIR [--context FILE] --out NEW_DIR [--into NAME.apace]' >&2
    echo '       apace-author replace DIR [--context FILE] TARGET PATH SNAPSHOT --out NEW_DIR' >&2
    exit 2
}
fail() { echo "$*" >&2; exit 1; }
action=$1
root=$2
shift 2
context=/dev/null
if [ "${1:-}" = --context ]; then
    [ "$#" -ge 2 ] || usage
    context=$2
    [ -f "$context" ] || fail 'Expected a file of read-only definitions.'
    shift 2
fi
into=
case $action in
    change|replace)
        if [ "$action" = replace ]; then
            [ "$#" = 5 ] || usage
            target=$1 path=$2 snapshot=$3
            shift 3
        fi
        [ "${1:-}" = --out ] && [ -n "${2:-}" ] || usage
        case $2 in /*) out=$2 ;; *) out=$PWD/$2 ;; esac
        [ ! -e "$out" ] && [ ! -L "$out" ] || fail 'Choose a new output directory.'
        shift 2
        if [ "$action" = change ] && [ "$#" = 2 ] && [ "$1" = --into ]; then
            case $2 in .*|*/*|*[[:cntrl:]]*) usage ;; *.apace) into=$2 ;; *) usage ;; esac
            shift 2
        fi
        [ "$#" = 0 ] || usage ;;
esac
[ -x "$bin/project" ] || fail 'Rebuild apace-author before editing a source directory.'
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-project.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export PROJECT_WORK=$work
frame() {
    if "$bin/project" < "$1" > "$2"; then return; fi
    # Pinpoint a malformed source on the error path only. Use the same
    # captured bytes even if someone has edited the directory meanwhile.
    if [ "$1" = "$work/raw" ]; then
        [ "$(wc -c < "$1")" -le 4194304 ] || fail 'Project source exceeds 4 MiB.'
        awk -v files="$count" 'BEGIN { RS="\036" }
            NR>files+1 { exit }
            { file=ENVIRON["PROJECT_WORK"] "/input" NR
              printf "%s", $0 > file; close(file) }
        ' "$1"
        i=0
        { printf '%s\n' "$context"; cat "$work/names"; } > "$work/files"
        while IFS= read -r name; do
            i=$((i + 1))
            if [ -f "$work/input$i" ] && ! "$bin/project" < "$work/input$i" > /dev/null; then
                APACE_LABEL=$name awk -v reason='Unmatched parenthesis.' \
                    -f "$here/diagnose.awk" "$work/input$i" >&2 || fail "Invalid source in $name."
                exit 1
            fi
        done < "$work/files"
    fi
    fail 'Check for unmatched parentheses, incomplete files or a project larger than 4 MiB.'
}
assemble() {
    frame "$work/raw" "$work/frames"
    awk -v assemble=1 -v count="$count" -f "$here/project.awk" phase=original "$work/frames" > "$1"
}
# Translate positions in the combined stream back to the original file.
# Diagnostics in proposals already refer to stdin and pass through unchanged.
run_author() {
    if "$author" "$@" 2> "$work/log"; then
        cat "$work/log" >&2
    else
        status=$?
        PROGRAM=$2 CONTEXT=$context awk '
            FILENAME==ARGV[1] { first[FNR-1]=$1; next }
            FILENAME==ARGV[2] { name[FNR]=$0; next }
            index($0,ENVIRON["PROGRAM"] ":")==1 {
                text=substr($0,length(ENVIRON["PROGRAM"])+2)
                n=text+0
                i=0
                while ((i+1) in first && first[i+1]<=n) ++i
                if (n>=first[i]) {
                    sub(/^[0-9]+/,n-first[i]+1,text)
                    print (i ? name[i] : ENVIRON["CONTEXT"]) ":" text
                    next
                }
            }
            { print }
        ' "$work/lines" "$work/names" "$work/log" >&2
        exit "$status"
    fi
}
count=0 slot=0
: > "$work/names"
cat < "$context" > "$work/context"
{
    cat "$work/context"
    for file in "$root"/*.apace; do
        [ -f "$file" ] && [ ! -L "$file" ] || fail 'Expected regular *.apace files in the source directory.'
        name=${file##*/}
        case $name in *[[:cntrl:]]*) fail 'Invalid source filename.' ;; esac
        printf '%s\n' "$name" >> "$work/names"
        count=$((count + 1))
        if [ "$name" = "$into" ]; then slot=$count; fi
        printf '\036'
        cat < "$file"
    done
} > "$work/raw"
assemble "$work/source"
# Include original headers, whitespace, source membership and names. The
# frame reader rejects embedded NULs. Separate names from bytes unambiguously.
{ cat "$work/names"; printf '\000'; cat "$work/raw"; printf '\000'; } > "$work/layout"
export APACE_AUTHOR_LAYOUT=$work/layout
case $action in
    replace) run_author replace "$work/source" "$target" "$path" "$snapshot" > "$work/proposed" ;;
    change) run_author change "$work/source" > "$work/proposed" ;;
    *) run_author "$action" "$work/source" "$@"; exit ;;
esac
unset APACE_AUTHOR_LAYOUT
if [ -n "$into" ] && [ "$slot" = 0 ]; then
    [ ! -e "$root/$into" ] || fail 'Choose a distinct source filename or match its exact spelling.'
    slot=$((count + 1))
fi
"$author" canon "$work/source" > "$work/base"
"$author" compact "$work/proposed" > "$work/compact"
for part in base proposed compact; do frame "$work/$part" "$work/$part.parts"; done
awk -v count="$count" -v into="$slot" -f "$here/project.awk" \
    phase=base "$work/base.parts" phase=draft "$work/proposed.parts" \
    phase=compact "$work/compact.parts" phase=original "$work/frames"
if [ "$slot" -gt "$count" ] && [ -f "$work/$slot" ]; then
    printf '%s\n' "$into" >> "$work/names"
    count=$slot
fi
{
    cat "$work/context"
    i=0
    while [ "$i" -lt "$count" ]; do
        i=$((i + 1))
        printf '\036'
        cat "$work/$i"
    done
} > "$work/raw"
assemble "$work/recovered"
run_author canon "$work/recovered" > "$work/checked"
cmp -s "$work/checked" "$work/proposed" || fail 'Assembled files differ from the proposed program.'
run_author check "$work/recovered" > /dev/null
mkdir "$out"
set -C
i=0
while IFS= read -r name; do
    i=$((i + 1))
    cat "$work/$i" > "$out/$name"
done < "$work/names"
printf '%s\n' "$out"
