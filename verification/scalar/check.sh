#!/bin/sh
# Build a private worker request from the same canonical bytes compiler B checked.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)

usage() {
    echo 'Usage: apace-author scalar FILE TARGET [DRAFT] [--json]' >&2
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
case $2 in ''|*[!a-z0-9_@]*|[0-9]*) usage ;; esac
if [ "$both" = 1 ] && [ "$1" = - ] && [ "$3" = - ]; then usage; fi
. "$here/engine.sh"
check_program "$1" base
if [ "$both" = 1 ]; then check_program "$3" draft; fi
compare_function "$2"
