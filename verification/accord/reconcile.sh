#!/bin/sh
# Prepare one immutable candidate. Publication and parent selection belong
# to the caller, which still has to deal with an intervening checkpoint.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 4 ]; then
    echo 'Usage: apace-author reconcile --accord STORE BASE_SNAPSHOT HEAD_SNAPSHOT DRAFT' >&2
    exit 2
fi
ac=${ACCORD:-accord}
if ! command -v "$ac" > /dev/null 2>&1; then
    echo 'Install Accord on PATH or set ACCORD to the executable.' >&2
    exit 2
fi
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-accord.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
store=$1
head=$3
# Reserve stdin for the draft when the caller passes "-".
"$ac" program "$store" "$2" < /dev/null > "$work/base"
"$ac" program "$store" "$head" < /dev/null > "$work/head"
"$here/../scalar/reconcile.sh" "$work/base" "$work/head" "$4" > "$work/verified"
result=$("$ac" apply-program "$store" "$head" "$work/verified")
"$ac" program "$store" "$result" > "$work/recovered"
if ! cmp -s "$work/verified" "$work/recovered"; then
    echo 'The recovered program differs from the verified result.' >&2
    exit 1
fi
printf '%s\n' "$result"
