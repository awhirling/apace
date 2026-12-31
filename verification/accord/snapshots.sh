#!/bin/sh
# Recover complete programs before invoking the file-based checker.
# Preparing a snapshot never publishes a checkpoint.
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
    echo '       apace-author rebase --project STORE PROJECT BASE_REVISION TASK < CHANGE' >&2
    echo '       apace-author COMMAND --accord STORE SNAPSHOT [ARGUMENTS]' >&2
    echo '       apace-author COMMAND --project STORE PROJECT BASE_REVISION [ARGUMENTS]' >&2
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
    focus:*|issue:*|verify:*|propose:*|diff:*)
        [ "$#" -ge 2 ] || usage
        if [ "$mode" = --project ] && [ "$#" -lt 3 ]; then usage; fi ;;
    reconcile:4|rebase:4|impact:3) ;;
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
# Leave stdin available for the task, proposal or draft.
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
        reconcile|rebase) set -- "$store" "$base" "$head" "$4" ;;
        *) shift 3; set -- "$store" "$base" "$@" ;;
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
author=$here/../../apps/author/apace-author
case $action in
    focus|issue|verify|propose|diff)
        # Only the base program determines the task and its scope, even
        # when another writer has already advanced the project.
        shift 2
        case $action:$# in
            focus:0) usage ;;
            focus:*|issue:0|issue:2|verify:1|propose:1) ;;
            diff:2|diff:3) [ "$1" = --task ] || usage ;;
            *) usage ;;
        esac
        "$author" "$action" "$work/base" "$@"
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
if [ "$action" = rebase ]; then
    "$author" rebase "$work/base" "$work/head" "$4" > "$work/verified"
    if [ "$mode" = --accord ]; then
        cat "$work/verified"
        exit 0
    fi
else
    "$here/../scalar/reconcile.sh" ${preserve:+"$preserve"} "$work/base" "$work/head" "$4" > "$work/verified"
fi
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
