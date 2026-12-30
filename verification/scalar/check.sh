#!/bin/sh
# Build a private worker request from the same canonical bytes compiler B checked.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)

usage() {
    echo 'Usage: apace-author scalar FILE TARGET [DRAFT] [--json]' >&2
    echo '       apace-author scalar FILE --all [--json]' >&2
    exit 2
}
json=0
both=0
case $# in
    2) ;;
    3) if [ "$3" = --json ]; then json=1; else both=1; fi ;;
    4) [ "$4" = --json ] || usage; json=1; both=1 ;;
    *) usage ;;
esac
case $2 in
    --all) [ "$both" = 0 ] || usage ;;
    ''|*[!a-z0-9_@]*|[0-9]*) usage ;;
esac
if [ "$both" = 1 ] && [ "$1" = - ] && [ "$3" = - ]; then usage; fi
. "$here/engine.sh"
check_program "$1" base
if [ "$2" = --all ]; then
    awk -f "$here/signatures.awk" "$work/base.canon" > "$work/candidates"
    sort "$work/candidates" > "$work/ordered"
    . "$here/batch.sh"
    exit
fi
if [ "$both" = 1 ]; then check_program "$3" draft; fi
compare_function "$2"
