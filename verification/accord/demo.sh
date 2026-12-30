#!/bin/sh
# Optional local planner exercise. Only "checkpoint" can advance a history.
set -eu
umask 077
export LC_ALL=C

usage() {
    cat >&2 <<'USAGE'
Set ACCORD to a built Accord command.
Usage: demo.sh prepare STORE PROJECT BASE PARENT TASK AUTHOR EVENT < CHANGE
       demo.sh replay STORE RECORD
       demo.sh checkpoint STORE PROJECT TASK RECORD
USAGE
    exit 2
}
fail() { echo "$1" >&2; exit 1; }
case ${1:-} in
    prepare) [ "$#" = 8 ] || usage ;;
    replay) [ "$#" = 3 ] || usage ;;
    checkpoint) [ "$#" = 5 ] || usage ;;
    *) usage ;;
esac
[ -x "${ACCORD:-}" ] && [ -f "$ACCORD" ] || usage
op=$1
store=$2
app=$(CDPATH='' cd -P "$(dirname "$0")/../../apps/author" && pwd)
bin=${APACE_AUTHOR_BUILD:-"$app/.build"}
tasks=${APACE_TASK_DIR:-"$bin/tasks"}
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-planner.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$work/tasks" "$work/scratch" "$work/base" "$work/parent" "$work/new"

# Recover only the replay inputs. Regenerate and compare the entire record,
# including the resulting snapshot, the pinned tools and the actual verdict.
field() { sed -n "s/^$1 //p" "$work/saved"; }
if [ "$op" = prepare ]; then
    project=$3
    base=$4
    parent=$5
    task=$6
    author=$7
    event=$8
else
    if [ "$op" = checkpoint ]; then record=$5; else record=$3; fi
    "$ACCORD" get "$store" "$record" > "$work/saved"
    project=$(field project)
    base=$(field base)
    parent=$(field parent)
    task=$(field task)
    author=$(field author)
    event=$(field event)
    if [ "$op" = checkpoint ]; then
        [ "$project" = "$3" ] && [ "$task" = "$4" ] ||
            fail 'The record is for a different project or task.'
    fi
fi
# Validate fields before using the task version as a file name.
for id in "$project" "$author" "$event"; do
    [ "${#id}" = 33 ] && [ "${id#@}" != "$id" ] || fail 'Expected an Accord ID.'
    case ${id#@} in *[!0-9a-f]*) fail 'Expected an Accord ID.' ;; esac
done
[ "${#task}" = 65 ] && [ "${task#t}" != "$task" ] || fail 'Expected an issued task version.'
case ${task#t} in *[!0-9a-f]*) fail 'Expected an issued task version.' ;; esac

# The program alone says nothing about file layout or unrelated tracked files.
# Reproduce the whole snapshot independently and refuse any other project shape.
snapshot() { "$ACCORD" snapshot "$1" "$2" --source planner.apace; }
recover() {
    selected=$("$ACCORD" resolve "$store" "$project" "$1")
    "$ACCORD" program "$store" "$selected" > "$2/planner.apace"
    reproduced=$(snapshot "$work/scratch" "$2")
    [ "$selected" = "$reproduced" ] || fail 'Expected only a canonical planner.apace source.'
}
recover "$base" "$work/base"
before=$selected
recover "$parent" "$work/parent"
current=$selected
if [ "$base" != "$parent" ]; then
    # A replay can be performed long after these revisions. Resolving
    # both independently would also allow a base newer than the parent.
    # Accord's log lists verified revisions from newest to oldest.
    "$ACCORD" log "$store" "$project" > "$work/log"
    awk -F '"' -v base="$base" -v parent="$parent" '
        { for (i = 2; i <= NF; i += 2) if ($i == "revision") {
            if ($(i+2) == parent) seen = 1
            if ($(i+2) == base && seen) found = 1
        } }
        END { exit !found }
    ' "$work/log" || fail 'The task base is not an ancestor of this parent.'
fi
held="$work/tasks/$task"
if [ "$op" != replay ]; then
    [ -f "$tasks/$task" ] || fail 'The issued task is missing or changed.'
fi
if [ "$op" = prepare ]; then
    observed=$("$ACCORD" head "$store" "$project")
    [ "$parent" = "$observed" ] || fail 'Stale parent. Prepare against the latest checkpoint.'
    cat < "$tasks/$task" > "$held"
    cat > "$work/change"
else
    "$ACCORD" get "$store" "$(field assignment)" > "$held"
    "$ACCORD" get "$store" "$(field proposal)" > "$work/change"
    if [ "$op" = checkpoint ]; then
        cmp -s "$held" "$tasks/$task" || fail 'The issued task is missing or changed.'
    fi
fi

# Keep a single version of the author and checker throughout this run.
cp "$app/apace-author" "$bin/author" "$bin/check" "$work"
export APACE_AUTHOR_BUILD="$work" APACE_TASK_DIR="$work/tasks"
candidate="$work/new/planner.apace"
if ! "$work/apace-author" rebase "$work/base/planner.apace" "$work/parent/planner.apace" \
    "$task" < "$work/change" > "$candidate" 2> "$work/verdict"; then
    cat "$work/verdict" >&2
    exit 1
fi
if cmp -s "$work/parent/planner.apace" "$candidate"; then
    [ "$op" = prepare ] || fail 'A replay record must describe an actual edit.'
    echo 'Unchanged. Nothing to checkpoint.' >&2
    exit 0
fi
awk '
    /^established exact [0-9]+ [0-9]+$/ { ok++ }
    /^established repair [0-9]+ [0-9]+ [0-9]+$/ { ok++ }
    END { exit NR != 1 || ok != 1 }
' "$work/verdict" || fail 'Expected a completed planner comparison.'

if [ "$op" = prepare ]; then
    assignment=$("$ACCORD" put "$store" "$held")
    proposal=$("$ACCORD" put "$store" "$work/change")
    next=$(snapshot "$store" "$work/new")
else
    assignment=$("$ACCORD" key "$held")
    proposal=$("$ACCORD" key "$work/change")
    next=$(snapshot "$work/scratch" "$work/new")
fi
"$ACCORD" program "$store" "$next" > "$work/recovered"
cmp -s "$candidate" "$work/recovered" || fail 'The saved program differs from the verified draft.'

driver=$("$ACCORD" key "$work/apace-author")
reader=$("$ACCORD" key "$work/author")
checker=$("$ACCORD" key "$work/check")
{
    printf 'apace-planner-checkpoint 1\nproject %s\nbase %s\nparent %s\n' "$project" "$base" "$parent"
    printf 'task %s\nauthor %s\nevent %s\n' "$task" "$author" "$event"
    printf 'assignment %s\nproposal %s\n' "$assignment" "$proposal"
    printf 'original %s\ncurrent %s\ncandidate %s\n' "$before" "$current" "$next"
    printf 'driver %s\nreader %s\nchecker %s\n' "$driver" "$reader" "$checker"
    cat "$work/verdict"
} > "$work/record"

if [ "$op" = prepare ]; then
    "$ACCORD" put "$store" "$work/record"
    exit 0
fi
cmp -s "$work/saved" "$work/record" || fail 'The replay did not reproduce the record.'
if [ "$op" = replay ]; then
    printf '%s\n' "$next"
    exit 0
fi
# Accord checks the parent under its own lock. A retry with the same event
# can still recover the original receipt after other revisions have landed.
"$ACCORD" checkpoint "$store" "$project" "$next" --parent "$parent" \
    --author "$author" --event "$event" --note "$work/record"
