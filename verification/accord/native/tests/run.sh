#!/bin/sh
# Run Accord's CLI checks on a private, single-process Apace build.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 2 ] || [ ! -x "$1" ] || [ ! -f "$2/tests/run.sh" ]; then
    echo "Usage: $0 COMPILER_B TRUSTED_ACCORD_SOURCE" >&2
    exit 2
fi
here=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
src=$(CDPATH='' cd -P "$2" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-native-check.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
work=$(CDPATH='' cd -P "$work" && pwd)
target=$work/target
app=$work/first
"$here/../../../compiler/process/build.sh" "$1" "$target"
"$here/build.sh" "$src" "$target" --source > "$work/complete.apace"
APACE_AUTHOR_BUILD="$target/lib" "$target/lib/apace-author" canon "$work/complete.apace" > "$work/sorted"
cmp "$work/complete.apace" "$work/sorted"
"$here/build.sh" "$src" "$target" "$app"
# Only the four .apace files are needed by the build. Copy the original
# black-box suites and their fixtures separately, after the executable exists.
cp "$src/store.apace" "$app"
mkdir "$app/tests" "$app/docs" "$app/docs/fixtures"
cp "$src/tests/flip.apace" "$src/tests/snapshots.sh" "$src/tests/comparison.sh" \
    "$src/tests/history.sh" "$app/tests"
cp -R "$src/docs/fixtures/repository" "$app/docs/fixtures/"
# Stop before the sibling's C crash harness and installation-specific cache
# tests. Guard the boundary so changed scripts cannot silently skip a suite.
grep -qx 'sh tests/recovery\.sh' "$src/tests/run.sh"
sed '/^sh tests\/recovery\.sh$/,$d' "$src/tests/run.sh" > "$app/tests/run.sh"
for suite in docs/fixtures/repository/check.sh tests/snapshots.sh tests/comparison.sh tests/history.sh; do
    grep -Fqx "sh $suite" "$app/tests/run.sh"
done
unset APACE_ROOT
sh "$app/tests/run.sh"
"$here/tests/recovery.sh" "$target" "$work/complete.apace" "$app/accord"
"$here/build.sh" "$src" "$target" "$work/second"
"$here/tests/incremental.sh" "$app" "$work/second" "$app/tests/flip.apace"
"$here/tests/projects.sh" "$app/accord" "$work/complete.apace" "$target"

# Selecting a directory inside objects must fail even several levels down.
mkdir "$work/store" "$work/project"
key=$("$app/accord" snapshot "$work/store" "$work/project")
within=$work/store/objects/nested/deeper
mkdir -p "$within"
reject() {
    if "$app/accord" "$@" > "$work/out" 2> "$work/error"; then exit 1; fi
    test ! -s "$work/out"
    test -s "$work/error"
}
reject snapshot "$work/store" "$within"
reject checkout "$work/store" "$key" "$within/checkout"
test ! -e "$within/checkout"

# An ordinary file may fill the entire preview buffer. Reject the next byte
# without changing the previous snapshot or returning a partial checkout.
dd if=/dev/zero of="$work/project/file" bs=1048576 count=1 2>/dev/null
key=$("$app/accord" snapshot "$work/store" "$work/project" --file file)
"$app/accord" checkout "$work/store" "$key" "$work/complete"
cmp "$work/project/file" "$work/complete/file"
printf x >> "$work/project/file"
reject snapshot "$work/store" "$work/project" --file file
test "$("$app/accord" verify-snapshot "$work/store" "$key")" = "$key"
echo 'Native Accord publication, history, comparison and recovery checks passed.'
