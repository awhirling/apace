#!/bin/sh
# Compile each snapshot once, then reuse the ordinary scalar checker and
# preserve all of its witnesses. Only complete reports reach stdout.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
usage() { echo 'Usage: apace-author impact [--preserve] FILE DRAFT [--json]' >&2; exit 2; }
preserve=0
if [ "${1:-}" = --preserve ]; then preserve=1; shift; fi
case $# in
    2) json=0 ;;
    3) [ "$3" = --json ] || usage; json=1 ;;
    *) usage ;;
esac
if [ "$1" = - ] && [ "$2" = - ]; then usage; fi
both=1
. "$here/engine.sh"
. "$here/product.sh"
check_program "$1" base
check_program "$2" draft
awk -v preserve="$preserve" -f "$here/dependencies.awk" -f "$here/impact.awk" \
    "$work/base.canon" "$work/draft.canon" > "$work/candidates"
if [ "$preserve" = 1 ]; then
    # Pure B has no state between calls. An unchanged caller observes
    # identical answers (or the same rejected calls) if every edit passes.
    awk '$3!="dependent" && $4!="label"' "$work/candidates" > "$work/edits"
    awk '$3=="dependent" || $4=="label"' "$work/candidates" > "$work/callers"
    sort "$work/edits" > "$work/ordered"
    sort "$work/callers" > "$work/dependents"
else
    sort "$work/candidates" > "$work/ordered"
fi

. "$here/batch.sh"
