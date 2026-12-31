#!/bin/sh
# The Mach-O reader shares the APX reader's byte and formatting helpers.
set -eu
umask 077
export LC_ALL=C
usage() {
    echo "Usage: $0 [--process PROCESS_TOOLS] OUTPUT | --source" >&2
    exit 2
}
app=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
author=$app/../author/apace-author
tools=
if [ "${1:-}" = --process ]; then
    [ "$#" = 3 ] && [ -x "$2/apace-process" ] || usage
    tools=$(CDPATH='' cd -P "$2" && pwd)
    export APACE_AUTHOR_BUILD="$tools/lib"
    author=$tools/lib/apace-author
    shift 2
fi
[ "$#" = 1 ] && [ -n "$1" ] || usage
work=$(mktemp -d "${TMPDIR:-/tmp}/inspect-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
"$author" canon "$app/inspect.apace" > "$work/elf"
"$author" canon "$app/apx.apace" > "$work/apx"
{
    sed 's/(export run)/(export)/' "$work/elf"
    sed '1d;s/(export run)/(export)/' "$work/apx"
    cat "$app/macho.apace" "$app/json.apace"
    if [ -n "$tools" ]; then
        sed 's/(export run)/(export)/' "$app/entry.apace"
        cat "$tools/lib/library.apace" "$app/process.apace"
    else
        cat "$app/entry.apace"
    fi
} > "$work/program"
if [ "$1" = --source ]; then
    "$author" canon "$work/program"
elif [ -n "$tools" ]; then
    "$tools/apace-process" "$work/program" "$1"
else
    "$author" build "$work/program" "$1"
fi
