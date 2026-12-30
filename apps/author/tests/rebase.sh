#!/bin/sh
# Reconcile whole resolved parts before checking a candidate against the head.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
a=apps/author/apace-author
p=verification/fixtures
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-rebase.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export APACE_TASK_DIR="$work/tasks"
issue() {
    src=$1
    "$a" list "$src" > "$work/index"
    rev=$(awk 'NR == 1 {print $2}' "$work/index")
    task=$("$a" issue "$src" <<TASK
(task move (base $rev) (mode develop) $2 (preserve exports) ${3:-})
TASK
)
}
edit() { printf '(change %s (task %s) %s)\n' "$rev" "$task" "$1" > "$work/change"; }
check() {
    rc=0
    "$a" rebase "$src" "$1" "$task" < "$work/change" > "$work/out" 2> "$work/log" || rc=$?
    if [ "$rc" != "$2" ] || ! grep -Fq "$3" "$work/log"; then
        printf 'Unexpected rebase of %s on %s, expected %s\n' "$src" "$1" "$3" >&2
        cat "$work/log" >&2
        exit 1
    fi
    if [ "$2" = 0 ]; then cmp "$4" "$work/out"; else test ! -s "$work/out"; fi
}
a_body='(set plan_write (body (call step size sent count)))'
b_parts='(set advance (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
  (require (and (le sent size) (le count (sub size sent))))
  (ensure (eq result (some (add sent count))))))
  (set advance (body (some (add sent count))))'
issue "$p/base.apace" '(write plan_write body)'
edit "$a_body"
check "$src" 0 'established exact' "$p/a.apace"
check "$p/a.apace" 0 unchanged "$p/a.apace"
check "$p/b.apace" 1 'precondition for input (0, 0, 1)'
grep -Fq '5592320 inputs fail.' "$work/log"
check verification/tests/changed.apace 1 'Conflict. This part changed'
# A newly weaker guarantee is the head's promise. Preserve it, including
# the allowed results, when checking a body-only edit.
sed '2s/(ensure (eq result .* (body/(ensure true)) (body/' "$p/a.apace" > "$work/weaker"
check verification/tests/weaker.apace 0 'established exact' "$work/weaker"

# Renaming and exchanging labels cannot redirect a write or a call.
rename() { sed 's/(label plan_write)/(label renamed)/;s/(label advance)/(label plan_write)/' "$1"; }
rename "$src" > "$work/moved"
rename "$p/a.apace" > "$work/expected"
"$a" format "$work/moved" > "$work/readable"
check "$work/readable" 0 'established exact' "$work/expected"
check "$work/expected" 0 unchanged "$work/expected"
sed '2s/(export plan_write)/(export other)/' "$src" > "$work/rebound"
check "$work/rebound" 1 'Conflict. The export changed'
# The original set is explicit even if identical to the base. A changed
# part at the head must still conflict, and scope is checked before skips.
edit '(set plan_write (body (if (gt count (sub size sent)) none (call step size sent count))))'
check "$p/a.apace" 1 'Conflict. This part changed'
edit '(set advance (label advance))'
check "$src" 1 'outside the issued task scope'
edit "$a_body"
printf '\n' > "$work/stale"
cat "$src" >> "$work/stale"
src="$work/stale"
check "$p/a.apace" 1 'Stale snapshot'

# Same pair of individually verified edits, in the opposite order. The
# proposed stricter precondition also has to cover a brand new caller.
issue "$p/base.apace" '(write advance contract body)'
edit "$b_parts"
check "$src" 0 'established exact' "$p/b.apace"
check "$p/a.apace" 1 'precondition for input (0, 0, 1)'
check "$p/shared.apace" 1 'precondition for input (0, 0, 1)'
# A disappeared target is a conflict even if its label still exists.
sed 's/@5437a6b4c7da4297a4812cd11e503825/@6437a6b4c7da4297a4812cd11e503825/g' "$src" > "$work/missing"
check "$work/missing" 1 'Conflict. The target was removed'
# Merge a rename and a body on the same definition. Keep unrelated
# additions, regardless of their order in the input file.
issue "$p/base.apace" '(write plan_write label body)'
edit "(set plan_write (label update)) $a_body"
sed '2s/(label plan_write)/(label update)/' "$p/shared.apace" > "$work/added"
{ head -1 "$work/added"; tail -n +2 "$work/added" | sort -r; } > "$work/backwards"
{ sed '2s/(label plan_write)/(label update)/' "$p/a.apace"; tail -2 "$p/shared.apace"; } > "$work/expected"
check "$work/backwards" 0 'established exact' "$work/expected"
check "$work/expected" 0 unchanged "$work/expected"
edit '(set plan_write (label update))'
sed '2s/(label plan_write)/(label update)/' "$p/a.apace" > "$work/label"
check "$p/a.apace" 0 'established exact' "$work/label"

# Repair cases use base argument names, bound to the original contract.
repair='(replace plan_write (when (eq (sum sent count) size)) (expect (some size)))'
fix='(set plan_write (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
   (require (le sent size))
   (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))'
issue verification/tests/changed.apace '(write plan_write contract body)' "$repair"
edit '(set plan_write (body (if (ge count (sub size sent)) none (call step size sent count))))'
check "$src" 1 'expected some(0) but got none'
edit "$fix $a_body"
rename "$src" > "$work/moved"
rename "$p/a.apace" > "$work/expected"
check "$work/moved" 0 'established repair 32896 0 32896' "$work/expected"
{ cat "$src"; printf '%32100s' ' '; } > "$work/padded"
check "$work/padded" 1 'unknown'
if grep -Fq 'Conflict' "$work/log"; then exit 1; fi
check "$work/expected" 0 unchanged "$work/expected"
test "$(cat "$work/log")" = unchanged
# With an open guarantee the helper alone can change the starting answer.
# Neither of the export parts was touched, so conflict comes from replay.
issue verification/tests/open.apace '(write plan_write contract body)' "$repair"
edit "$fix $a_body"
sed '3s/(body .*/(body none))/' "$src" > "$work/other"
check "$work/other" 1 'starting behavior'
echo 'Concurrent planner checks passed.'
