#!/bin/sh
# Two assignments at one revision. Only the reviewer saves a checkpoint.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../.."
ac=${ACCORD:?Set ACCORD to the path of a native Accord build}
a=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-tasks.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export APACE_TASK_DIR="$work/task records"
store="$work/shared store"
mkdir "$store" "$work/tree"
project=$("$ac" id)
author=$("$ac" id)
tip() { "$ac" head "$store" "$project"; }
save() {
    "$ac" checkpoint "$store" "$project" "$1" --parent "$2" \
        --author "$author" --event "$("$ac" id)" > "$work/receipt"
}
at_base() {
    action=$1
    shift
    "$a" "$action" --project "$store" "$project" "$revision" "$@"
}
reject() {
    reason=$1
    shift
    if "$@" > "$work/out" 2> "$work/err" || [ -s "$work/out" ] ||
        ! grep -Fq "$reason" "$work/err"; then
        echo "Expected '$reason' from $*" >&2
        cat "$work/err" >&2
        exit 1
    fi
}

# Keep noncanonical whitespace, a cross-file call and an executable attachment.
"$a" canon verification/scalar/tests/impact.apace > "$work/program"
awk 'NR==1 || /[(]label low_bits[)]/' "$work/program" |
    sed 's/(contract /(contract    /' > "$work/tree/helper"
awk '!/[(]label low_bits[)]/' "$work/program" > "$work/tree/callers"
printf 'fixture\000\377' > "$work/tree/asset"
chmod 700 "$work/tree/asset"
original=$("$ac" snapshot "$store" "$work/tree" --source helper --source callers --file asset)
save "$original" none
revision=$(tip)
at_base focus low_bits > "$work/focus"
base=$(awk 'NR==1 {print $2}' "$work/focus")
printf 'Give the helper a shorter name.\n' > "$work/request"
rename=$(at_base issue --request "$work/request" <<EOF
(task rename (base $base) (mode develop) (write low_bits label) (preserve exports))
EOF
)
rewrite=$(at_base issue <<EOF
(task rewrite (base $base) (mode develop) (write low_bits body) (preserve exports))
EOF
)
printf '(change %s (task %s) (set low_bits (label nibble)))\n' "$base" "$rename" > "$work/name"
printf '(change %s (task %s) (set low_bits (body (rem n 16))))\n' "$base" "$rewrite" > "$work/body"
at_base rebase "$rename" < "$work/name" > "$work/keys"
renamed=$(sed -n '3p' "$work/keys")
printf '%s\n' "$revision" "$original" "$renamed" > "$work/expected"
cmp "$work/expected" "$work/keys"
test "$(tip)" = "$revision"
save "$renamed" "$revision"
parent=$(tip)
test "$parent" != "$revision"

# The second author still sees the assigned program, including its old label.
at_base focus low_bits "$rewrite" > "$work/scoped"
"$a" focus "$work/program" low_bits "$rewrite" > "$work/local"
cmp "$work/local" "$work/scoped"
at_base propose "$rewrite" < "$work/body" > "$work/proposal"
at_base verify "$rewrite" < "$work/body" > "$work/verified"
cmp "$work/proposal" "$work/verified"
grep -Fq '(label low_bits)' "$work/verified"
at_base diff --task "$rewrite" --json < "$work/body" > "$work/report"
grep -Fq '"decision":"established"' "$work/report"

# Reject a competing rename, a write outside the task and a behavioral change
# before importing any candidate, including unreferenced new objects.
"$ac" verify-store "$store" --manifest > "$work/before"
sed 's/nibble/mask/' "$work/name" | reject 'Conflict. This part changed' at_base rebase "$rename"
sed 's/(body (rem n 16))/(label mask)/' "$work/body" | reject 'outside' at_base rebase "$rewrite"
sed 's/rem n 16/rem n 15/' "$work/body" | reject 'refuted' at_base rebase "$rewrite"
# Return an intact but wrong snapshot instead of applying the change. Apace
# must recover the actual candidate and compare it with the verified bytes.
(
    cat > "$work/probe" <<'PROBE'
#!/bin/sh
if [ "$1" = apply-program ]; then printf '%s\n' "$3"; exit 0; fi
exec "$real" "$@"
PROBE
    chmod 700 "$work/probe"
    export real="$ac" ACCORD="$work/probe"
    reject 'differs from the verified result' at_base rebase "$rewrite" < "$work/body"
)
"$ac" verify-store "$store" --expect "$work/before" > "$work/inventory"
test "$(tip)" = "$parent"

at_base rebase "$rewrite" < "$work/body" > "$work/keys"
candidate=$(sed -n '3p' "$work/keys")
printf '%s\n' "$parent" "$renamed" "$candidate" > "$work/expected"
cmp "$work/expected" "$work/keys"
test "$(tip)" = "$parent"
"$ac" checkout "$store" "$candidate" "$work/review"
sed 's/(label low_bits)/(label nibble)/;s/(band n 15)/(rem n 16)/' "$work/tree/helper" > "$work/helper"
cmp "$work/helper" "$work/review/helper"
cmp "$work/tree/callers" "$work/review/callers"
cmp "$work/tree/asset" "$work/review/asset"
test -x "$work/review/asset"
save "$candidate" "$parent"
test "$("$ac" resolve "$store" "$project" "$(tip)")" = "$candidate"
reject 'stale parent' save "$renamed" "$parent"
echo 'Two scoped tasks shared one Accord revision and preserved the newer label and source layout.'
