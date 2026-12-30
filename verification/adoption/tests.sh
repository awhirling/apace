#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../.."
tool=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-adoption-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export APACE_TASK_DIR="$work/issuer records"
plans=verification/fixtures
cases=verification/tests
bug="$cases/changed.apace"
reviewed="$plans/a.apace"

reject() {
    reason=$1
    shift
    status=0
    "$tool" "$@" > "$work/rejected" 2> "$work/error" || status=$?
    if [ "$status" != 1 ] || [ -s "$work/rejected" ] || ! grep -Fq "$reason" "$work/error"; then
        echo "Expected '$reason' from $*" >&2
        cat "$work/error" >&2
        exit 1
    fi
}
snapshot() {
    "$tool" list "$1" > "$work/index"
    awk 'NR==1 {print $2}' "$work/index"
}
report() {
    "$tool" diff "$1" "$2" --json > "$work/report" || return 1
    cut -d '"' -f 6 "$work/report"
}
issue() {
    printf '(task repair (base %s) (mode develop) (write plan_write contract body) (preserve exports) %s)\n' "$rev" "$1"
}
proposal() {
    printf '(change %s (task %s)\n' "$rev" "$task"
    printf '  (set plan_write (contract (in (size u8) (sent u8) (count u8)) (out (option u8)) (require %s) (ensure %s)))\n' "$1" "$2"
    printf '  (set plan_write (body %s)) %s)\n' "$3" "${4:-}"
}

rev=$(snapshot "$bug")
task=$(issue '' | "$tool" issue "$bug")
admit='(le sent size)'
answer='(if (le (sum sent count) size) (some (add sent count)) none)'
promise="(eq result $answer)"
step='(call step size sent count)'
guard="(if (gt count (sub size sent)) none $step)"
proposal "$admit" "$promise" "$step" > "$work/fix"
proposal "$admit" "$promise" "$guard" > "$work/rewrite"
id=$(report "$bug" "$reviewed")
grep -Fq '"changed":32896,' "$work/report"
reject 'refuted result' verify "$bug" "$task" < "$work/fix"
reject 'Expected an adoption ID' verify "$bug" "$task" --adopt "$id" < "$work/fix"

# Two issuers recording the same decision must publish only one complete record.
"$tool" adopt "$bug" "$reviewed" "$task" "$id" > "$work/one" &
pid=$!
"$tool" adopt "$bug" - "$task" "$id" < "$reviewed" > "$work/two"
wait "$pid"
cmp "$work/one" "$work/two"
approval=$(cat "$work/one")
saved="$APACE_TASK_DIR/$approval"
sed -n '2p' "$saved" | cmp - "$work/report"
tail -n +3 "$saved" | cmp - "$reviewed"
reject 'refuted result' verify "$bug" "$task" < "$work/fix"
verify() {
    "$tool" verify "$bug" "$task" --adopt "$approval" > "$work/draft" 2> "$work/verdict" ||
        { cat "$work/verdict" >&2; exit 1; }
    grep -Fxq "established adoption $approval" "$work/verdict"
    cmp "$work/draft" "$1"
}
verify "$reviewed" < "$work/fix"
verify "$plans/base.apace" < "$work/rewrite"

# The proposed implementation must match the approved outcome everywhere.
disallow() {
    reject "$1" verify "$bug" "$task" --adopt "$approval"
}
for input in '6 6 0' '6 3 2'; do
    set -- $input
    skip="(and (eq size $1) (and (eq sent $2) (eq count $3)))"
    proposal "$admit" "(eq result (if $skip none $answer))" "(if $skip none $step)" |
        disallow "refuted result $input"
done
proposal "$admit" true "$step" | disallow 'refuted allowed'
proposal true "$promise" "(if (gt sent size) none $step)" | disallow 'refuted domain'
proposal "$admit" "$promise" none | disallow 'refuted ensure'
proposal "$admit" "$promise" "$step" '(set advance (label advance))' | disallow 'outside the issued task'
sed "s/$task/tbad/" "$work/fix" | disallow 'mismatched task'

# The reviewed reference needs the same grants as the rewrite. A private
# label is invisible in the behavioral comparison but still needs permission.
sed 's/(label advance)/(label helper)/' "$reviewed" > "$work/renamed"
other=$(report "$bug" "$work/renamed")
reject 'outside the issued task' adopt "$bug" "$work/renamed" "$task" "$other"
sed 's/@5437/@6437/g' "$reviewed" > "$work/replaced"
other=$(report "$bug" "$work/replaced")
reject 'same definition IDs' adopt "$bug" "$work/replaced" "$task" "$other"
sed 's/(export plan_write)/(export changed)/' "$reviewed" > "$work/interface"
reject 'complete comparison' adopt "$bug" "$work/interface" "$task" "$id"

# No differences, lost inputs, bad programs, partial coverage and a case
# already attached to the task are all ineligible.
other=$(report "$bug" "$bug")
reject 'no behavioral change' adopt "$bug" "$bug" "$task" "$other"
other=$(report "$bug" "$cases/restricted.apace")
reject 'drops admitted inputs' adopt "$bug" "$cases/restricted.apace" "$task" "$other"
reject 'complete comparison' adopt "$bug" "$plans/ab.apace" "$task" "$id"
reject 'complete comparison' adopt "$bug" "$cases/partial.apace" "$task" "$id"
awk 'NR==2 {
    e = "(le sent size)"
    for (i=0; i<200; i++) e = "(not " e ")"
    sub(/\(le sent size\)/, e)
} {print}' "$reviewed" > "$work/costly"
if "$tool" diff "$bug" "$work/costly" --json > "$work/incomplete"; then exit 1; fi
grep -Fq '"coverage":"partial"' "$work/incomplete"
other=$(cut -d '"' -f 6 "$work/incomplete")
reject 'complete comparison' adopt "$bug" "$work/costly" "$task" "$other"
repair='(replace plan_write (when (eq (sum sent count) size)) (expect (some size)))'
explicit=$(issue "$repair" | "$tool" issue "$bug")
reject 'without replace or extend' adopt "$bug" "$reviewed" "$explicit" "$id"

# Even equivalent behavior and different task attachments require their own
# explicit review. Saved evidence, the tool and the task must all still match.
printf '%s\n' "$repair" > "$work/request"
noted=$(issue '' | "$tool" issue "$bug" --request "$work/request")
reject 'comparison has changed' verify "$bug" "$noted" --adopt "$approval" < "$work/fix"
reject 'does not match' adopt "$bug" "$plans/base.apace" "$task" "$id"
{ cat "$bug"; printf '\n'; } > "$work/stale"
reject 'comparison has changed' verify "$work/stale" "$task" --adopt "$approval" < "$work/fix"
(
    mkdir "$work/alternate"
    bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
    cp "$bin/author" "$work/alternate"
    printf '#!/bin/sh\nexec "$ORIGINAL_CHECKER"\n' > "$work/alternate/check"
    chmod +x "$work/alternate/check"
    export ORIGINAL_CHECKER="$bin/check" APACE_AUTHOR_BUILD="$work/alternate"
    disallow 'comparison has changed' < "$work/fix"
)
mv "$saved" "$work/saved"
disallow 'Unknown adoption' < "$work/fix"
sed 's/"changed":32896/"changed":1/' "$work/saved" > "$saved"
disallow 'stored adoption has changed' < "$work/fix"
reject 'Cannot store' adopt "$bug" "$reviewed" "$task" "$id"
mv "$work/saved" "$saved"
printf 'altered request\n' >> "$APACE_TASK_DIR/$task"
disallow 'stored task has changed' < "$work/fix"

# An explicit adoption can include new inputs and changes to the guarantee
# alone. Replay checks those commitments even when actual answers match.
task=$noted
other=$(report "$bug" "$plans/extended.apace")
approval=$("$tool" adopt "$bug" "$plans/extended.apace" "$task" "$other")
proposal true "$promise" "(if (gt sent size) none $step)" | verify "$plans/extended.apace"
proposal "$admit" "$promise" "$step" | disallow 'refuted domain'
bug="$plans/base.apace"
rev=$(snapshot "$bug")
task=$(issue '' | "$tool" issue "$bug")
other=$(report "$bug" "$cases/weaker.apace")
approval=$("$tool" adopt "$bug" "$cases/weaker.apace" "$task" "$other")
proposal "$admit" true "$guard" | verify "$cases/weaker.apace"
proposal "$admit" "$promise" "$guard" | disallow 'refuted allowed'
echo 'Behavioral adoption passed.'
