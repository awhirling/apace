#!/bin/sh
# Recover complete programs before invoking the file-based checker. Only
# reconciliation prepares a candidate. No operation publishes a checkpoint.
set -eu
umask 077
export LC_ALL=C
usage() {
    echo 'Usage: apace-author scalar --accord STORE SNAPSHOT TARGET [DRAFT_SNAPSHOT] [--json]' >&2
    echo '       apace-author scalar --accord STORE SNAPSHOT --all [--json]' >&2
    echo '       apace-author impact --accord STORE BASE_SNAPSHOT DRAFT_SNAPSHOT [--json]' >&2
    echo '       apace-author reconcile --accord STORE BASE_SNAPSHOT HEAD_SNAPSHOT DRAFT' >&2
    echo '       apace-author scalar --project STORE PROJECT BASE_REVISION TARGET [--json]' >&2
    echo '       apace-author impact --project STORE PROJECT BASE_REVISION [--json]' >&2
    echo '       apace-author reconcile --project STORE PROJECT BASE_REVISION DRAFT' >&2
    echo '       apace-author rebase --accord STORE BASE_SNAPSHOT HEAD_SNAPSHOT TASK < CHANGE' >&2
    echo '       apace-author COMMAND --accord STORE SNAPSHOT [ARGUMENTS]' >&2
    exit 2
}
[ "$#" -ge 2 ] || usage
action=$1
shift
preserve=
if [ "$1" = --preserve ]; then preserve=--preserve; shift; fi
mode=${1:-}
case $mode in --accord|--project) ;; *) usage ;; esac
shift
json=
case $action:$# in
    focus:3|focus:4|issue:2|issue:4|verify:3|propose:3|diff:4|diff:5|rebase:4)
        [ "$mode" = --accord ] || usage
        if [ "$action" = diff ] && [ "$3" != --task ]; then usage; fi ;;
    reconcile:4|impact:3) ;;
    scalar:4)
        if [ "$mode" = --accord ] && [ "$4" = --json ]; then json=--json; fi ;;
    impact:4) [ "$4" = --json ] || usage; json=--json ;;
    scalar:3) [ "$mode" = --accord ] || usage ;;
    scalar:5) [ "$5" = --json ] || usage; json=--json ;;
    *) usage ;;
esac
if [ "$mode" = --project ] && [ "$action" = scalar ]; then
    case $4 in --all|--json) usage ;; esac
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
# Leave stdin available for a reconciliation draft.
recover() { "$ac" program "$store" "$1" < /dev/null > "$work/$2"; }
if [ "$mode" = --project ]; then
    # Both snapshots and the parent come from the same catalog. A later
    # checkpoint still has to match that parent.
    "$ac" resolve "$store" "$2" "$3" --with-head < /dev/null > "$work/keys"
    if ! {
        IFS= read -r base &&
        IFS= read -r parent &&
        IFS= read -r head &&
        [ -n "$base" ] && [ -n "$parent" ] && [ -n "$head" ] &&
        ! IFS= read -r extra && [ -z "$extra" ]
    } < "$work/keys"; then
        echo 'Expected the base snapshot, current revision and current snapshot from Accord.' >&2
        exit 1
    fi
    case $action in
        scalar) set -- "$store" "$base" "$4" "$head" ${json:+"$json"} ;;
        impact) set -- "$store" "$base" "$head" ${json:+"$json"} ;;
        reconcile) set -- "$store" "$base" "$head" "$4" ;;
    esac
fi
base_key=$2
recover "$base_key" base
second_input() {
    if [ "$1" = "$base_key" ]; then
        cp "$work/base" "$work/$2"
    else
        recover "$1" "$2"
    fi
}
case $action in
    focus|issue|verify|propose|diff|rebase)
        # Authoring against stored bytes has the same stdout as against
        # a file. It never imports the candidate or advances a project.
        shift 2
        if [ "$action" = rebase ]; then
            second_input "$1" head
            set -- "$work/head" "$2"
        fi
        "$here/../../apps/author/apace-author" "$action" "$work/base" "$@"
        exit ;;
    scalar)
        if [ "$#" = 5 ] || { [ "$#" = 4 ] && [ -z "$json" ]; }; then
            [ "$3" != --all ] || usage
            second_input "$4" draft
            set -- "$work/base" "$3" "$work/draft"
        else
            set -- "$work/base" "$3"
        fi
        "$here/../scalar/check.sh" "$@" ${json:+"$json"}
        exit ;;
    impact)
        second_input "$3" draft
        "$here/../scalar/impact.sh" ${preserve:+"$preserve"} "$work/base" "$work/draft" ${json:+"$json"}
        exit ;;
esac
head=$3
second_input "$head" head
"$here/../scalar/reconcile.sh" ${preserve:+"$preserve"} "$work/base" "$work/head" "$4" > "$work/verified"
result=$("$ac" apply-program "$store" "$head" "$work/verified")
# Independently read back the candidate even when its key is unchanged.
recover "$result" recovered
if ! cmp -s "$work/verified" "$work/recovered"; then
    echo 'The recovered program differs from the verified result.' >&2
    exit 1
fi
if [ "$mode" = --project ]; then
    printf '%s\n' "$parent" "$head" "$result"
else
    printf '%s\n' "$result"
fi
