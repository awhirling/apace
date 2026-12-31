#!/bin/sh
# Requires a built apace-author. Keep Accord's builds, indexes, stores and
# all checkpoint writes inside this disposable directory.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -x "$1/tools/compile.sh" ]; then
    echo "Usage: $0 PATH_TO_ACCORD_SOURCE" >&2
    exit 2
fi
src=$(CDPATH='' cd -P "$1" && pwd)
cd "$(dirname "$0")/../.."
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
store="$work/project store"
mkdir "$store" "$work/tree"
compiler/process/build.sh "$bin/compiler" "$work/target"
"$src/tools/compile.sh" "$work/target" "$work/accord"
export ACCORD="$work/accord/accord" APACE_TASK_DIR="$work/task records"
app=apps/author/apace-author
# The same executable should preserve editable layout and reproduce the
# compiler input for the programs used to build it.
round_trip() {
    mkdir "$work/$2"
    cp "$1" "$work/$2/source"
    "$app" canon "$1" > "$work/expected"
    key=$("$ACCORD" snapshot "$store" "$work/$2" --source source)
    "$ACCORD" program "$store" "$key" > "$work/exported"
    cmp "$work/expected" "$work/exported"
    "$ACCORD" checkout "$store" "$key" "$work/$2-copy"
    cmp "$1" "$work/$2-copy/source"
}
round_trip compiler/b.apace compiler
round_trip apps/author/author.apace author
"$src/tools/compile.sh" "$work/target" --source > "$work/full.apace"
round_trip "$work/full.apace" native
echo 'Compiler B, author and Accord source round trips passed.'
bridge=verification/accord/demo.sh
plans=verification/fixtures
project=$("$ACCORD" id)
author=$("$ACCORD" id)
head() { "$ACCORD" head "$store" "$project"; }
save() {
    cp "$1" "$work/tree/planner.apace"
    shift
    snap=$("$ACCORD" snapshot "$store" "$work/tree" --source planner.apace "$@")
    previous=$(head)
    "$ACCORD" checkpoint "$store" "$project" "$snap" --parent "$previous" \
        --author "$author" --event "$("$ACCORD" id)" > "$work/receipt"
    head
}
prepare() {
    "$bridge" prepare "$store" "$project" "$base" "$1" "$task" "$author" "$2"
}
checkpoint() { "$bridge" checkpoint "$store" "$project" "$task" "$1"; }
replay() { "$bridge" replay "$store" "$1"; }
reject() {
    reason=$1
    shift
    prior=$(head)
    if "$@" > "$work/out" 2> "$work/err" || [ -s "$work/out" ] ||
        ! grep -Fq "$reason" "$work/err" || [ "$(head)" != "$prior" ]; then
        echo "Expected a refusal containing '$reason' from $*" >&2
        cat "$work/err" >&2
        exit 1
    fi
}

base=$(save "$plans/base.apace")
original=$("$ACCORD" resolve "$store" "$project" "$base")
"$ACCORD" program "$store" "$original" > "$work/start"
cmp "$plans/base.apace" "$work/start"
"$app" focus "$work/start" plan_write > "$work/focus"
rev=$(awk 'NR == 1 {print $2}' "$work/focus")
printf 'Remove the redundant check.\n\n' > "$work/request"
task=$("$app" issue "$work/start" --request "$work/request" <<END
(task remove_guard (base $rev) (mode develop)
  (write plan_write body) (preserve exports))
END
)
cat > "$work/change" <<END
(change $rev (task $task)
  (set plan_write (body (call step size sent count))))
END
event=$("$ACCORD" id)
printf '(change %s (task %s) (set advance (label next_write)))\n' "$rev" "$task" |
    reject 'outside' prepare "$base" "$event"
record=$(prepare "$base" "$event" < "$work/change")
test "$(head)" = "$base"
test -n "$record"

# A and B pass separately, but the second edit would violate the new
# helper precondition. Restoring the same bytes still changes the parent.
other=$(save "$plans/b.apace")
reject 'Stale parent' prepare "$base" "$event" < "$work/change"
reject '(0, 0, 1)' prepare "$other" "$event" < "$work/change"
"$ACCORD" restore "$store" "$project" "$base" --parent "$other" \
    --author "$author" --event "$("$ACCORD" id)" > "$work/receipt"
restored=$(head)
test "$restored" != "$base"
test "$("$ACCORD" resolve "$store" "$project" "$restored")" = "$original"
reject 'stale parent' checkpoint "$record"
"$ACCORD" get "$store" "$record" > "$work/old"
sed "s/^base .*/base $restored/" "$work/old" > "$work/future"
reject 'not an ancestor' replay "$("$ACCORD" put "$store" "$work/future")"

# A different layout or an extra file must never disappear in a rebase.
printf 'guide\n' > "$work/tree/guide"
with_file=$(save "$plans/base.apace" --file guide)
reject 'canonical planner.apace' prepare "$with_file" "$event" < "$work/change"
{ printf '(apace 0)\r\n'; tail -n +2 "$work/start"; } > "$work/crlf"
with_layout=$(save "$work/crlf")
reject 'canonical planner.apace' prepare "$with_layout" "$event" < "$work/change"

# Rebase over a helper rename. Verify the entire resulting program and
# prove replay works even without the original request or proposal paths.
printf '(change %s (set advance (label next_write)))\n' "$rev" |
    "$app" change "$work/start" > "$work/renamed"
parent=$(save "$work/renamed")
event=$("$ACCORD" id)
record=$(prepare "$parent" "$event" < "$work/change")
test "$(head)" = "$parent"
"$ACCORD" get "$store" "$record" > "$work/record"
grep -Fx "base $base" "$work/record" >/dev/null
grep -Fx "parent $parent" "$work/record" >/dev/null
grep -Fx "event $event" "$work/record" >/dev/null
grep -Fx 'established exact 8421376 8421376' "$work/record" >/dev/null
proposal=$(sed -n 's/^proposal //p' "$work/record")
"$ACCORD" get "$store" "$proposal" > "$work/recovered"
cmp "$work/change" "$work/recovered"
mv "$APACE_TASK_DIR/$task" "$work/grant"
rm "$work/change" "$work/request" "$work/start"
candidate=$(replay "$record")
"$ACCORD" program "$store" "$candidate" > "$work/result"
sed 's/(label advance)/(label next_write)/' "$plans/a.apace" > "$work/expected"
cmp "$work/result" "$work/expected"
reject 'missing or changed' checkpoint "$record"
mv "$work/grant" "$APACE_TASK_DIR/$task"
reject 'different project' "$bridge" checkpoint "$store" "$("$ACCORD" id)" "$task" "$record"
for field in candidate checker; do
    sed "s/^$field .*/$field $original/" "$work/record" > "$work/altered"
    reject 'did not reproduce' checkpoint "$("$ACCORD" put "$store" "$work/altered")"
done
checkpoint "$record" > "$work/receipt"
saved=$(head)
test "$("$ACCORD" resolve "$store" "$project" "$saved")" = "$candidate"
"$ACCORD" receipt "$store" "$project" "$event" > "$work/again"
cmp "$work/receipt" "$work/again"
"$ACCORD" get "$store" "$saved" > "$work/revision"
grep -F "(checkpoint $record)" "$work/revision" >/dev/null
prepare "$saved" "$("$ACCORD" id)" < "$work/recovered" > "$work/unchanged" 2> "$work/err"
test ! -s "$work/unchanged"
grep -F 'Unchanged' "$work/err" >/dev/null
test "$(head)" = "$saved"

# An intervening checkpoint cannot change an existing event's result.
later=$(save "$plans/base.apace")
checkpoint "$record" > "$work/retry"
test "$(head)" = "$later"
grep -F "\"revision\":\"$saved\"" "$work/retry" >/dev/null
grep -F "\"head\":\"$later\"" "$work/retry" >/dev/null

# Also replay an intentional change. The new guarantee and answer must
# change together on every exact fit, and nowhere else.
bad=verification/tests/changed.apace
base=$(save "$bad")
"$app" focus "$bad" plan_write > "$work/focus"
rev=$(awk 'NR == 1 {print $2}' "$work/focus")
task=$("$app" issue "$bad" <<END
(task repair (base $rev) (mode develop)
  (write plan_write contract body) (preserve exports)
  (replace plan_write (when (eq (sum sent count) size)) (expect (some size))))
END
)
record=$(prepare "$base" "$("$ACCORD" id)" <<END
(change $rev (task $task)
  (set plan_write
    (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
      (require (le sent size))
      (ensure (eq result
        (if (le (sum sent count) size) (some (add sent count)) none)))))
  (set plan_write (body (call step size sent count))))
END
)
"$ACCORD" get "$store" "$record" > "$work/record"
grep -Fx 'established repair 32896 0 32896' "$work/record" >/dev/null
fixed=$(replay "$record")
"$ACCORD" program "$store" "$fixed" > "$work/result"
cmp "$plans/a.apace" "$work/result"
test "$(head)" = "$base"
"$ACCORD" verify-history "$store" "$project" --full > "$work/history"
echo 'Accord planner checkpoint and evidence replay passed.'
verification/accord/refactor.sh
verification/accord/concurrent.sh
