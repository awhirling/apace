#!/bin/sh
# A single managed file and a binary attachment. Only the private test
# project is advanced. Apace checks the source, Accord checks the parent.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../.."
ac=${ACCORD:?Set ACCORD to the path of a native Accord build}
a=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-refactor.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
store=$work/store
mkdir "$store" "$work/tree"
project=$("$ac" id)
author=$("$ac" id)
tip() { "$ac" head "$store" "$project"; }
save() {
    "$ac" checkpoint "$store" "$project" "$1" --parent "$2" \
        --author "$author" --event "$("$ac" id)"
}
snapshot() { "$ac" snapshot "$store" "$work/tree" --source code --file asset; }
edit() {
    printf '(change %s %s)\n' "$base" "$1" | "$a" change "$work/original" > "$work/tree/code"
    snapshot
}

cp verification/scalar/tests/impact.apace "$work/tree/code"
printf 'base\000' > "$work/tree/asset"
original=$(snapshot)
save "$original" none > "$work/start"
first=$(tip)
"$ac" program "$store" "$original" > "$work/original"
"$a" focus "$work/original" low_bits > "$work/focus"
base=$(awk 'NR == 1 {print $2}' "$work/focus")
proposed=$(edit '(set low_bits (body (rem n 16)))')
inline=$(edit '(set selected (body (gt (band n 15) 0)))')
printf 'later\000\377' > "$work/tree/asset"
chmod 700 "$work/tree/asset"
renamed=$(edit '(set low_bits (label nibble))')
save "$renamed" "$first" > "$work/rename"
parent=$(tip)
current=$("$ac" resolve "$store" "$project" "$parent")
"$ac" program "$store" "$current" > "$work/current"
"$ac" program "$store" "$proposed" > "$work/draft"
"$ac" checkout "$store" "$current" "$work/candidate"
"$a" reconcile "$work/original" "$work/current" "$work/draft" > "$work/merged" 2> "$work/report"
grep -Fq 'Combined draft.  4 established' "$work/report"
cp "$work/merged" "$work/candidate/code"
merged=$("$ac" snapshot "$store" "$work/candidate" --source code --file asset)
expected=$(edit '(set low_bits (label nibble)) (set low_bits (body (rem n 16)))')
test "$merged" = "$expected"
test "$(tip)" = "$parent"

# An issued task uses the same canonical bytes whether supplied directly
# or read from the store. Rebase prints a draft without importing it.
export APACE_TASK_DIR="$work/tasks"
"$a" focus --accord "$store" "$original" low_bits > "$work/from-store"
cmp "$work/focus" "$work/from-store"
task=$(printf '(task rewrite (base %s) (mode develop) (write low_bits body) (preserve exports))\n' "$base" |
    "$a" issue --accord "$store" "$original")
printf '(change %s (task %s) (set low_bits (body (rem n 16))))\n' "$base" "$task" > "$work/change"
"$a" verify --accord "$store" "$original" "$task" < "$work/change" > "$work/verified"
cmp "$work/draft" "$work/verified"
"$a" diff --accord "$store" "$original" --task "$task" --json < "$work/change" > "$work/scoped"
grep -Fq '"decision":"established"' "$work/scoped"
"$a" rebase --accord "$store" "$original" "$current" "$task" < "$work/change" > "$work/combined"
cmp "$work/merged" "$work/combined"
"$a" impact --preserve --accord "$store" "$original" "$proposed" --json > "$work/impact"
grep -Fq '"preserved":3,"established":1' "$work/impact"
test "$(tip)" = "$parent"

# Resolve both snapshots in a single pass and leave stdin for the draft.
"$a" reconcile --project "$store" "$project" "$first" - < "$work/draft" > "$work/observed" 2> "$work/report"
printf '%s\n' "$parent" "$current" "$merged" > "$work/want"
cmp "$work/want" "$work/observed"
test "$(tip)" = "$parent"

# A concurrent width change moves the head. Check the parent again on
# save, then show why the inlining proposal fails on the newer revision.
wider=$(edit '(set low_bits (label nibble)) (set low_bits (body (band n 31)))')
save "$wider" "$parent" > "$work/winner"
latest=$(tip)
if save "$merged" "$parent" > "$work/out" 2> "$work/err"; then exit 1; fi
test ! -s "$work/out"
grep -Fq 'stale parent' "$work/err"
"$ac" program "$store" "$("$ac" resolve "$store" "$project" "$latest")" > "$work/later"
"$ac" program "$store" "$inline" > "$work/inline"
if "$a" reconcile "$work/original" "$work/later" "$work/inline" > "$work/out" 2> "$work/err"; then exit 1; fi
test ! -s "$work/out"
grep -Fq 'Original proposal.  2 established' "$work/err"
grep -Fq 'Example  (16, true)  true -> false' "$work/err"
test "$(tip)" = "$latest"
echo 'Accord snapshots preserved the newer attachment and rejected a stale save and an unsafe refactor.'

# The same decision on snapshots preserves a helper move, spacing and an
# executable attachment at the newer head. Feed the proposed program on stdin.
split="$work/project with spaces"
mkdir "$split"
awk 'NR == 1 || /[(]label nibble[)]/' "$work/current" |
    sed 's/(label nibble)/(label   nibble)/' > "$split/helper"
awk '!/[(]label nibble[)]/' "$work/current" > "$split/callers"
cp -p "$work/tree/asset" "$split/asset"
split_snapshot() {
    "$ac" snapshot "$store" "$split" --source helper --source callers --file asset
}
moved=$(split_snapshot)
sed 's/(band n 15)/(rem n 16)/' "$split/helper" > "$work/changed"
mv "$work/changed" "$split/helper"
intended=$(split_snapshot)
test "$moved" != "$intended"
candidate=$("$a" reconcile --accord "$store" "$original" "$moved" - < "$work/draft" 2> "$work/report")
test "$candidate" = "$intended"
grep -Fq 'Original proposal.' "$work/report"
grep -Fq 'Combined draft.' "$work/report"
"$ac" program "$store" "$candidate" > "$work/result"
cmp "$work/merged" "$work/result"
test "$("$a" reconcile --accord "$store" "$original" "$current" "$work/draft" 2> "$work/report")" = "$expected"
if "$a" reconcile --accord "$store" "$original" "$wider" "$work/inline" > "$work/out" 2> "$work/err"; then exit 1; fi
test ! -s "$work/out"
grep -Fq 'Example  (16, true)  true -> false' "$work/err"
test "$(tip)" = "$latest"
echo 'Accord reconciliation kept the newer file layout and left the head alone.'

# The same source bytes must yield the same report, even when the programs
# are split or the check fails. Include the identifier and the witness.
compare_report() {
    want=$1
    shift
    rc=0
    "$@" > "$work/actual" || rc=$?
    test "$rc" = "$want"
    cmp "$work/direct" "$work/actual"
}
"$a" scalar "$work/original" low_bits --json > "$work/direct"
compare_report 0 "$a" scalar --accord "$store" "$original" low_bits --json
"$a" scalar "$work/original" --all > "$work/direct"
compare_report 0 "$a" scalar --accord "$store" "$original" --all
"$a" scalar "$work/original" low_bits "$work/draft" > "$work/direct"
compare_report 0 "$a" scalar --accord "$store" "$original" low_bits "$proposed"
"$a" impact "$work/current" "$work/merged" --json > "$work/direct"
compare_report 0 "$a" impact --accord "$store" "$moved" "$candidate" --json
rc=0
"$a" impact "$work/original" "$work/later" > "$work/direct" || rc=$?
test "$rc" = 1
compare_report 1 "$a" impact --accord "$store" "$original" "$wider"
compare_report 1 "$a" impact --project "$store" "$project" "$first"
rc=0
"$a" scalar "$work/original" low_bits "$work/later" --json > "$work/direct" || rc=$?
test "$rc" = 1
compare_report 1 "$a" scalar --accord "$store" "$original" low_bits "$wider" --json
compare_report 1 "$a" scalar --project "$store" "$project" "$first" low_bits --json
"$a" scalar "$work/later" nibble "$work/later" > "$work/direct"
compare_report 0 "$a" scalar --project "$store" "$project" "$latest" nibble
"$a" impact "$work/later" "$work/later" --json > "$work/direct"
compare_report 0 "$a" impact --project "$store" "$project" "$latest" --json
# One immutable snapshot needs one input recovery. Even a no-op candidate
# must be recovered again after apply-program.
(
    cat > "$work/probe" <<'PROBE'
#!/bin/sh
set -eu
if [ "$1" = program ]; then echo read >> "$calls"; fi
exec "$real" "$@"
PROBE
    chmod 700 "$work/probe"
    export real="$ac" calls="$work/reads" ACCORD="$work/probe"
    compare_report 0 "$a" impact --project "$store" "$project" "$latest" --json
    test "$(wc -l < "$calls")" -eq 1
    : > "$calls"
    test "$("$a" reconcile --accord "$store" "$original" "$original" "$work/original" 2> "$work/err")" = "$original"
    test "$(wc -l < "$calls")" -eq 2
)
reject() {
    if "$a" "$@" > "$work/out" 2> "$work/err"; then exit 1; fi
    test ! -s "$work/out"
    test -s "$work/err"
}
reject reconcile --project "$store" "$project" "$first" "$work/inline"
grep -Fq 'Example  (16, true)  true -> false' "$work/err"
reject reconcile --project "$store" "$project" "$original" "$work/draft"
reject impact --project "$store" "$author" "$first"
reject impact --project "$store" "$project" "$first" --other
reject scalar --project "$store" "$project" "$first" --all
reject scalar --project "$store" "$project" "$first"
reject scalar --accord "$store" "$original" --all "$wider"
reject scalar --accord "$store" "$latest" nibble
reject impact --accord "$store" "$moved" invalid
reject impact --accord "$store" "$moved" "$intended" --other
reject reconcile --accord "$store" "$original" "$current"
test "$(tip)" = "$latest"
echo 'Stored programs and local files gave the same scalar and impact reports.'
