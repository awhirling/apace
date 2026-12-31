#!/bin/sh
# Compare complete stdout, stderr and status with the bounded stream build.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -x "$1/apace-process" ]; then
    echo "Usage: $0 PROCESS_TOOLS" >&2
    exit 2
fi
tools=$(CDPATH='' cd -P "$1" && pwd)
app=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
root=$app/../..
work=$(mktemp -d "${TMPDIR:-/tmp}/inspect-files.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
work=$(CDPATH='' cd -P "$work" && pwd)
inspect=$work/apace-inspect
"$app/build.sh" "$work/stream"
"$app/build.sh" --process "$tools" "$inspect"
"$app/build.sh" --process "$tools" --source > "$work/program"
APACE_AUTHOR_BUILD="$tools/lib" "$tools/lib/apace-author" canon "$work/program" > "$work/sorted"
cmp "$work/program" "$work/sorted"

compare() {
    code=0
    "$inspect" "$@" > "$work/out" 2> "$work/err" || code=$?
    if [ "$code" != "$expected" ]; then
        echo "Got exit $code for ${1:-stdin}, expected $expected" >&2
        cat "$work/err" >&2
        exit 1
    fi
    cmp "$work/reference" "$work/out"
    cmp "$work/diagnostic" "$work/err"
}
image() {
    expected=$2
    rc=0
    "$work/stream" < "$1" > "$work/reference" 2> "$work/diagnostic" || rc=$?
    test "$rc" = "$expected"
    compare < "$1"
    compare - < "$1"
    compare "$1" <&-
}
xxd -r -p "$root/docs/fixtures/reverse.hex" > "$work/file with spaces"
image "$work/file with spaces" 0
image "$root/bootstrap/seed/0/expander.elf" 0
image "$inspect" 0
for row in reverse service/writer; do
    xxd -r -p "$root/docs/fixtures/$row.apx.hex" > "$work/-"
    (cd "$work" && image ./- 0)
done
: > "$work/empty"
image "$work/empty" 1
printf 'APX' > "$work/short"
image "$work/short" 1

# A short read can occur at any byte offset within the current input word.
awk -v image="$work/table" -v slots=1024 -v sites=1024 -f "$app/tests/apx/tables.awk" > "$work/rows"
image "$work/table" 0
cmp "$work/rows" "$work/out"
dd if="$work/table" bs=131 count=1 2>/dev/null > "$work/first"
{ cat "$work/first"; dd if="$work/table" bs=131 skip=1 2>/dev/null; } | compare -
(
    cd "$work"
    awk -v image=table -v commands=1024 -v sections=1024 -f "$app/tests/macho/fixtures.awk" > rows
    image ./table 0
    cmp rows out
    head -c 8191 table > truncated
    image ./truncated 1
)

cp "$work/file with spaces" "$work/full"
for bytes in 8191 8192 8193 16777216; do
    truncate -s "$bytes" "$work/full"
    image "$work/full" 0
done
printf x >> "$work/full"
expected=64
: > "$work/reference"
: > "$work/diagnostic"
compare < "$work/full"
compare - < "$work/full"
printf 'The file exceeds 16 MiB.\n' > "$work/diagnostic"
compare "$work/full"
printf 'Usage: apace-inspect [--json] [FILE|-]\n' > "$work/diagnostic"
compare "$work/full" other

# A read failure must produce no partial report. A failed write is an I/O error.
expected=65
: > "$work/diagnostic"
compare <&-
rc=0
"$inspect" "$work/file with spaces" >&- 2> "$work/err" || rc=$?
test "$rc" = 65
test ! -s "$work/err"
ln -s 'file with spaces' "$work/link"
mkfifo "$work/pipe"
printf 'Could not read a regular file.\n' > "$work/diagnostic"
for path in "$work" "$work/link" "$work/pipe" "$work/missing" '' /dev/null; do
    compare "$path" < "$work/file with spaces"
done
echo 'File, stdin, multi-block reports and inspector I/O checks passed.'

"$app/tests/json.sh" "$inspect"
