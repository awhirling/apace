#!/bin/sh
# The Mach-O reader shares the APX reader's byte and formatting helpers.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ]; then
    echo "Usage: $0 OUTPUT | --source" >&2
    exit 2
fi
app=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
author=$app/../author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/inspect-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
"$author" canon "$app/inspect.apace" > "$work/elf"
"$author" canon "$app/apx.apace" > "$work/apx"
{
    sed 's/(export run)/(export)/' "$work/elf"
    sed '1d;s/(export run)/(export)/' "$work/apx"
    cat "$app/macho.apace"
    cat "$app/entry.apace"
} > "$work/program"
case $1 in
    --source) "$author" canon "$work/program" ;;
    *) "$author" build "$work/program" "$1" ;;
esac
