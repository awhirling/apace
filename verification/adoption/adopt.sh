#!/bin/sh
# An issuer explicitly adopts an unscoped report for a particular task.
# Verifying a rewrite never changes the task or records another decision.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
author="$here/../../apps/author"
tool="$author/apace-author"
bin=${APACE_AUTHOR_BUILD:-"$author/.build"}
tasks=${APACE_TASK_DIR:-"$bin/tasks"}

usage() {
    echo 'Usage: apace-author adopt BASE REVIEWED TASK REPORT' >&2
    echo '       apace-author verify BASE TASK --adopt ADOPTION < CHANGE' >&2
    exit 2
}
fail() { echo "$1" >&2; exit 1; }
handle() {
    [ "${#1}" = 65 ] || return 1
    case $1 in "$2"*) ;; *) return 1 ;; esac
    case ${1#?} in *[!0-9a-f]*) return 1 ;; esac
}
fingerprint() {
    if command -v sha256sum > /dev/null; then
        digest=$(sha256sum < "$1") || return 1
    else
        digest=$(shasum -a 256 < "$1") || return 1
    fi
    printf '%s' "${digest%% *}"
}

[ "$#" = 5 ] || usage
case $1 in
    adopt)
        task=$4
        handle "$5" d || fail 'Expected a reviewed report ID.'
        if [ "$2" = - ] && [ "$3" = - ]; then usage; fi ;;
    verify)
        [ "$4" = --adopt ] && [ "$2" != - ] || usage
        task=$3
        handle "$5" a || fail 'Expected an adoption ID.' ;;
    *) usage ;;
esac
handle "$task" t || fail 'Expected an issued task version.'
[ -f "$tasks/$task" ] || fail 'Unknown task version.'
[ -x "$bin/author" ] && [ -x "$bin/check" ] || fail 'Build apace-author first.'

work=$(mktemp -d "${TMPDIR:-/tmp}/apace-adopt.XXXXXXXX")
pending=
trap 'rm -rf "$work"; if [ -n "$pending" ]; then rm -f "$pending"; fi' EXIT
trap 'exit 1' HUP INT TERM
# Pin the checker across both comparisons. The author reads the very task
# whose first line we inspect, including its independently checked version.
export APACE_AUTHOR_BUILD="$work/bin" APACE_TASK_DIR="$work/tasks"
mkdir "$work/bin" "$work/tasks"
cp "$bin/author" "$bin/check" "$work/bin"
cat < "$tasks/$task" > "$work/tasks/$task"
IFS= read -r record < "$work/tasks/$task"
case $record in
    *' (preserve exports exact))') ;;
    *) fail 'Adoption requires an exact task without replace or extend cases.' ;;
esac
if [ "$2" = - ]; then cat > "$work/base"; else cat < "$2" > "$work/base"; fi
if [ "$1" = adopt ]; then
    if [ "$3" = - ]; then cat > "$work/reviewed"; else cat < "$3" > "$work/reviewed"; fi
else
    [ -f "$tasks/$5" ] || fail 'Unknown adoption ID.'
    cat < "$tasks/$5" > "$work/saved"
    [ "a$(fingerprint "$work/saved")" = "$5" ] || fail 'The stored adoption has changed.'
    # Never interpret the saved JSON as proof. Recover only the source,
    # preserving the exact bytes, then regenerate the whole record.
    tail -n +3 "$work/saved" > "$work/reviewed"
fi

"$tool" diff "$work/base" "$work/reviewed" --json > "$work/report" ||
    fail 'Adoption requires a complete comparison of two valid planners. Run diff for details.'
{
    printf 'apace-adoption 1 %s\n' "$task"
    cat "$work/report" "$work/reviewed"
} > "$work/record"
if [ "$1" = verify ]; then
    cmp -s "$work/record" "$work/saved" ||
        fail 'The task, base or reviewed comparison has changed.'
elif ! grep -Fq "{\"version\":1,\"report\":\"$5\"," "$work/report"; then
    fail 'The reviewed report does not match this comparison.'
fi

# Only read fields emitted by our successful, unscoped v1 comparison.
# "changed" counts the union across domains, permissions and answers.
grep -Fq '"policy":"exact","coverage":"complete"' "$work/report" &&
    grep -Fq '"checked":16777216,"remaining":0,' "$work/report" ||
    fail 'The comparison is incomplete.'
grep -Fq '"lost":{"coverage":"complete","inputs":0}' "$work/report" ||
    fail 'Cannot adopt a draft that drops admitted inputs.'
grep -Eq '"changed":[1-9][0-9]*,' "$work/report" ||
    fail 'There is no behavioral change to adopt.'

# Derive the reviewed writes and have the native author check their scope.
# Require an exact reconstruction so no omitted edit can slip through.
"$tool" canon "$work/base" > "$work/before"
"$tool" canon "$work/reviewed" > "$work/after"
snapshot=s$(fingerprint "$work/base")
awk -v base="$snapshot" -v task="$task" -f "$here/parts.awk" \
    "$work/before" "$work/after" > "$work/change" ||
    fail 'Adoption requires the same definition IDs.'
"$tool" propose "$work/base" "$task" < "$work/change" > "$work/rebuilt"
cmp -s "$work/rebuilt" "$work/after" || fail 'Cannot reconstruct the reviewed edits.'

if [ "$1" = adopt ]; then
    adoption=a$(fingerprint "$work/record")
    pending=$(mktemp "$tasks/.adopt.XXXXXXXX")
    cat "$work/record" > "$pending"
    if [ -d "$tasks/$adoption" ] || ! ln "$pending" "$tasks/$adoption" 2>/dev/null; then
        [ -f "$tasks/$adoption" ] && cmp -s "$pending" "$tasks/$adoption" ||
            fail 'Cannot store the adoption.'
    fi
    printf '%s\n' "$adoption"
    exit 0
fi

# Exact agreement with the reviewed program also preserves the base on
# every input outside the adopted difference. Check all private functions.
"$tool" propose "$work/base" "$task" > "$work/candidate"
{ cat "$work/reviewed"; printf '\n'; cat "$work/candidate"; } > "$work/comparison"
"$work/bin/check" < "$work/comparison" > "$work/verdict" ||
    fail 'Could not complete the comparison with the reviewed draft.'
if ! awk '
    !/^established exact [1-9][0-9]* [0-9]+$/ { exit 1 }
    END { if (NR != 1) exit 1 }
' "$work/verdict"; then
    cat "$work/verdict" >&2
    fail 'Could not verify exact agreement with the reviewed draft.'
fi
printf 'established adoption %s\n' "$5" >&2
cat "$work/candidate"
