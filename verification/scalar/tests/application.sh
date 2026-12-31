#!/bin/sh
# Verify and run a refactor in the complete inspector. The renamed head
# exercises a fresh check, not reuse of the original comparison.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
w=$(mktemp -d "${TMPDIR:-/tmp}/apace-inspector-edit.XXXXXXXX")
trap 'rm -rf "$w"' EXIT
a=apps/author/apace-author
export APACE_TASK_DIR="$w/tasks"
apps/inspect/build.sh --source > "$w/base"
"$a" focus "$w/base" fits > "$w/focus"
base=$(awk 'NR==1{print $2}' "$w/focus")
edit() { printf '(change %s %s)\n' "$base" "$2" | "$a" change "$w/base" > "$w/$1"; }
rename='(set fits (label range_fits))'
rewrite='(set fits (body (and (le size used) (le offset (sub used size)))))'
edit head "$rename"
edit draft "$rewrite"
edit expected "$rename $rewrite"
# Strict verification must still report incomplete caller validity.
if "$a" impact "$w/base" "$w/draft" --json > "$w/report" 2> "$w/log"; then exit 1; fi
grep -Fq '"established":1,"refuted":0,"unknown":6' "$w/report"
"$a" impact --preserve "$w/base" "$w/draft" --json > "$w/report"
grep -Fq '"preserved":6,"established":1,"refuted":0,"unknown":0' "$w/report"
"$a" reconcile --preserve "$w/base" "$w/head" "$w/draft" > "$w/combined"
cmp "$w/expected" "$w/combined"
issue() {
    printf '(task inspect (base %s) (mode develop) (write %s) (preserve exports))\n' "$base" "$1" |
        "$a" issue "$w/base" 2> "$w/issue"
}
propose() { printf '(change %s (task %s) %s)\n' "$base" "$task" "$1" > "$w/change"; }
reject() {
    reason=$1
    shift
    if "$a" "$@" < "$w/change" > "$w/out" 2> "$w/error"; then exit 1; fi
    test ! -s "$w/out"
    grep -Fq "$reason" "$w/error"
}
task=$(issue 'fits body')
grep -Fq 'Scalar baseline' "$w/issue"
"$a" focus "$w/base" fits "$task" > "$w/grant"
grep -Fq 'write' "$w/grant"
propose "$rewrite"
"$a" propose "$w/base" "$task" < "$w/change" > "$w/proposed"
cmp "$w/proposed" "$w/draft"
"$a" diff "$w/base" --task "$task" --json < "$w/change" > "$w/report"
grep -Fq "\"task\":\"$task\",\"scope\":\"authorized\",\"decision\":\"established\"" "$w/report"
grep -Fq '"preserved":6,"established":1,"refuted":0,"unknown":0' "$w/report"
"$a" verify "$w/base" "$task" < "$w/change" > "$w/verified" 2> "$w/error"
cmp "$w/draft" "$w/verified"
reject 'Stale snapshot' verify "$w/head" "$task"
"$a" rebase "$w/base" "$w/head" "$task" < "$w/change" > "$w/combined" 2> "$w/error"
cmp "$w/expected" "$w/combined"
grep -Fq 'Current head.' "$w/error"
"$a" build "$w/combined" "$w/inspect"
"$w/inspect" < bootstrap/seed/0/expander.elf > "$w/result"
cmp apps/inspect/tests/expander.txt "$w/result"
# Decode the checked-in hex fixture with POSIX printf so the verification
# suite also runs in the minimal Linux bootstrap environment.
octets=$(sed 's/[0-9a-f][0-9a-f]/0x&/g' docs/fixtures/reverse.apx.hex)
printf '%b' "$(printf '\\0%03o' $octets)" | "$w/inspect" > "$w/report"
cmp apps/inspect/tests/apx/reverse.txt "$w/report"
# Change the specification too. Both versions are valid. The new answer
# at the exact end of a file still blocks the entire merge.
broken='(set fits (contract (in (used u32) (offset u32) (size u32)) (out bool) (require true)
    (ensure (eq result (and (gt used offset) (le size (sub used offset)))))))
    (set fits (body (and (gt used offset) (le size (sub used offset)))))'
edit broken "$broken"
reject 'Conflict' rebase "$w/base" "$w/broken" "$task"
propose "$broken"
reject 'outside' verify "$w/base" "$task"
task=$(issue 'fits contract body')
propose "$broken"
reject '(0, 0, 0)' verify "$w/base" "$task"
reject 'Answers changed  4,294,967,296' rebase "$w/base" "$w/head" "$task"
if "$a" diff "$w/base" --task "$task" --json < "$w/change" > "$w/report"; then exit 1; fi
grep -Fq '"decision":"refuted"' "$w/report"
grep -Fq '"input":[0, 0, 0],"before":true,"after":false' "$w/report"
if "$a" reconcile --preserve "$w/base" "$w/head" "$w/broken" > "$w/out" 2> "$w/error"; then exit 1; fi
test ! -s "$w/out"
grep -Fq 'Answers changed  4,294,967,296' "$w/error"
if grep -q 'dependent  preserved' "$w/error"; then exit 1; fi
# A large unsupported signature still permits display-only changes.
if issue 'validate body' > "$w/task"; then exit 1; fi
test ! -s "$w/task"
grep -Fq 'No verdict' "$w/issue"
task=$(issue 'validate label')
propose '(set validate (label validate_segments))'
"$a" verify "$w/base" "$task" < "$w/change" > "$w/renamed" 2> "$w/report"
grep -Fq '(label validate_segments)' "$w/renamed"
grep -Fq '0 established, 0 refuted, 0 unknown' "$w/report"
echo 'Inspector refactor survived a concurrent rename and rejected a changed exact fit.'
