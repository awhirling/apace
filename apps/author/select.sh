#!/bin/sh
# Select from the native reader's resolved focus. Use the same pinned source
# for every target and for the final native change, including local aliases.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
author=$here/apace-author
usage() {
    echo 'Usage: apace-author focus FILE TARGET [TARGET ...] --body | --contract | --shared | --outline [PATH] | --expression PATH' >&2
    echo '       apace-author replace FILE TARGET PATH SNAPSHOT < EXPRESSION' >&2
    exit 2
}
[ "$#" -ge 4 ] || usage
action=$1
source=$2
shift 2
case $action in
    replace)
        [ "$#" = 3 ] && [ "$source" != - ] || usage
        mode=replace
        path=$2
        snapshot=$3
        case $snapshot in s*[!0-9a-f]*|'') usage ;; s*) ;; *) usage ;; esac
        [ "${#snapshot}" = 65 ] || usage
        set -- "$1" ;;
    focus)
        snapshot=
        path=0
        mode= ;;
    *) usage ;;
esac
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-select.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
while [ "$#" -gt 0 ]; do
    case $1 in
        --*) break ;;
        ''|*[!a-z0-9_@]*) usage ;;
    esac
    printf '%s\n' "$1" >> "$work/targets"
    shift
done
[ -s "$work/targets" ] || usage
if [ "$action" = focus ]; then
    case ${1:-}:$# in
        --body:1|--contract:1|--shared:1|--outline:1) ;;
        --outline:2|--expression:2) path=$2 ;;
        *) usage ;;
    esac
    mode=${1#--}
fi
case $path in ''|*[!0-9.]*) usage ;; esac
if [ "$source" = - ]; then cat > "$work/source"; else cat < "$source" > "$work/source"; fi
if [ "$action" = replace ]; then
    # Do not allow awk implementations that stop at NUL to silently drop a suffix.
    cat > "$work/expression"
    if [ "$(wc -c < "$work/expression")" -gt 4194304 ]; then
        echo 'Expression exceeds 4 MiB.' >&2
        exit 1
    fi
    tr -d '\000' < "$work/expression" > "$work/clean"
    if ! cmp -s "$work/expression" "$work/clean"; then
        echo 'Invalid byte in expression.' >&2
        exit 1
    fi
else
    : > "$work/expression"
fi
while IFS= read -r target; do
    "$author" focus "$work/source" "$target" >> "$work/views"
done < "$work/targets"
awk -v mode="$mode" -v path="$path" -v expected="$snapshot" \
    -f "$here/select.awk" "$work/views" "$work/expression" > "$work/result"
if [ "$action" = replace ]; then
    "$author" change "$work/source" < "$work/result"
else
    cat "$work/result"
fi
