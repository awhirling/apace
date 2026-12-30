#!/bin/sh
# Compare the exact nine-byte diagnostics from one or more native compilers.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -eq 0 ]; then
    echo "Usage: $0 COMPILER [COMPILER ...]" >&2
    exit 2
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-diagnostics.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

# Preserve the source offsets in bootstrap/planner.md.
reverse=docs/fixtures/reverse.apace
bump=bootstrap/fixtures/bump.apace
sed "1s/$/$(printf '\r')/" "$reverse" > "$tmp/crlf"
head -c 850 "$reverse" > "$tmp/no-lf"
sed 's/(use flip @1/(use flip @0/' "$reverse" > "$tmp/missing"
sed 's/255/256/' "$bump" > "$tmp/literal"
sed 's/(add value 1)/(add value (u32 1))/' "$bump" > "$tmp/type"
long=$(printf '%129s' '' | tr ' ' x)
sed "s/(let value /(let $long /" "$bump" > "$tmp/name"
sed 's/(finish bytes)/(finish i)/' docs/fixtures/staged.apace > "$tmp/scope"
sed 's/(stop (first (second s)))/(stop 0)/' bootstrap/fixtures/rotate.apace > "$tmp/stop"

cp compiler/fixtures/cycle.apace "$tmp/cycle"
cp compiler/fixtures/nominal.apace "$tmp/nominal"
sed 's/(present false) (value 0)/(value 0) (present false)/' compiler/fixtures/table.apace > "$tmp/order"
sed 's/ (none (stop sum_bytes))//' compiler/fixtures/options.apace > "$tmp/incomplete"
sed 's/((some n) (next (add sum_bytes n)))/(none (next sum_bytes))/' compiler/fixtures/options.apace > "$tmp/duplicate"
sed 's/(if (gt end cursor) (some 1) none)/(let x none (some 1))/' compiler/fixtures/options.apace > "$tmp/unknown"
sed 's/ 2 (make/ 4294967295 (make/' compiler/fixtures/records.apace > "$tmp/large"

while read -r name expected; do
    for compiler do
        status=0
        "$compiler" < "$tmp/$name" > "$tmp/output" 2> "$tmp/error" || status=$?
        od -An -v -tx1 "$tmp/error" > "$tmp/hex"
        actual=$(tr -d '[:space:]' < "$tmp/hex")
        if [ "$status" -ne 1 ] || [ -s "$tmp/output" ] || [ "$actual" != "$expected" ]; then
            echo "$compiler failed $name (status $status, stderr $actual, expected $expected)" >&2
            exit 1
        fi
    done
done <<'CASES'
crlf       010900000000000000
no-lf      015203000000000000
missing    02ea02000000000000
literal    016501000000000000
type       026c01000000000000
name       043901000007000000
scope      023502000000000000
stop       026601000000000000
cycle      021902000000000000
nominal    02e400000000000000
order      02be01000000000000
incomplete 018201000000000000
duplicate  02bd01000000000000
unknown    02e702000000000000
large      040401000008000000
CASES
