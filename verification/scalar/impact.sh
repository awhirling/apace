#!/bin/sh
# Compile each snapshot once, then reuse the ordinary scalar checker and
# preserve all of its witnesses. Only complete reports reach stdout.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
usage() { echo 'Usage: apace-author impact FILE DRAFT [--json]' >&2; exit 2; }
case $# in
    2) json=0 ;;
    3) [ "$3" = --json ] || usage; json=1 ;;
    *) usage ;;
esac
if [ "$1" = - ] && [ "$2" = - ]; then usage; fi
both=1
. "$here/engine.sh"
check_program "$1" base
check_program "$2" draft
awk -f "$here/dependencies.awk" -f "$here/impact.awk" \
    "$work/base.canon" "$work/draft.canon" > "$work/candidates"
sort "$work/candidates" > "$work/ordered"

. "$here/batch.sh"
