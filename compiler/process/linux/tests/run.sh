#!/bin/sh
# Exercise the raw compiler without relying on the process build wrapper.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 1 ] || [ ! -x "$1" ] || [ ! -f "$1" ]; then
    echo "Usage: $0 LINUX_PROCESS_COMPILER" >&2
    exit 2
fi
case $1 in /*) compiler=$1 ;; *) compiler=$PWD/$1 ;; esac
case ${TMPDIR:-/tmp} in /*) root=${TMPDIR:-/tmp} ;; *) root=$PWD/$TMPDIR ;; esac
tmp=$(mktemp -d "$root/apace-process-test.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
CDPATH='' cd -P "$(dirname "$0")/../../../.."
p=compiler/process
printf '(apace 0)\n' > "$tmp/source"
cat "$p/import.apace" "$p/linux/tests/calls.apace" >> "$tmp/source"

# Each edit is still ordinary B. Only the process profile should reject it.
reject() {
    sed "$2" "$tmp/source" > "$tmp/changed"
    status=0
    "$compiler" < "$tmp/changed" > "$tmp/product" 2> "$tmp/error" || status=$?
    if [ "$status" -ne 1 ] || [ -s "$tmp/product" ] || ! cmp "$tmp/expected" "$tmp/error"; then
        echo "Expected a process signature diagnostic for $1" >&2
        exit 1
    fi
}
# Category 2 at the entry definition after the 216-byte prefix.
printf '\002\330\000\000\000\000\000\000\000' > "$tmp/expected"
reject identity 's/@00000000000000000000000000000001/@00000000000000000000000000000002/g'
reject label 's/(label system)/(label change)/'
reject dummy 's/4294967295/4294967294/'
reject input 's/(input (array u8 0))/(input (array u8 1))/'
reject output 's/(pair (array u8 0) u32)/(pair (array u8 1) u32)/;s/(fill u8 0 0)/(fill u8 1 0)/'

compile() {
    "$compiler" < "$1" > "$tmp/body.o" 2> "$tmp/error"
    test ! -s "$tmp/error"
}
compile "$tmp/source"
cp "$tmp/body.o" "$tmp/first.o"
compile "$tmp/source"
cmp "$tmp/first.o" "$tmp/body.o"
readelf -Wr "$tmp/body.o" > "$tmp/relocations"
awk '
    /R_X86_64_/ { total++ }
    /R_X86_64_PLT32 .* host - 4$/ { host++ }
    /R_X86_64_32 .* \.bss \+ 0$/ { frames++ }
    END { exit !(total == 2 && host == 1 && frames == 1) }
' "$tmp/relocations"

# Enter through the normal System V main. Both a direct and a nested request
# must reach host on an aligned stack. Preserve all eight bits of its status.
run() {
    cc -no-pie -Wl,--fatal-warnings "$p/linux.S" "$tmp/body.o" -o "$tmp/example"
    status=0
    "$tmp/example" a b c d <&- > "$tmp/out" 2> "$tmp/error" || status=$?
    if [ "$status" -ne "$1" ] || [ -s "$tmp/out" ] || [ -s "$tmp/error" ]; then
        echo "Expected exit $1 and empty streams, got exit $status" >&2
        exit 1
    fi
}
run 217

# The zero-capacity output count and private fault paths must survive relinking.
sed 's/(fill u8 0 0) (u32 0)/(fill u8 0 0) (u32 1)/' "$tmp/source" > "$tmp/changed"
compile "$tmp/changed"
run 66
sed '/(label indirect)/s/(require true)/(require false)/' "$tmp/source" > "$tmp/changed"
compile "$tmp/changed"
run 68

# Link the private frames with use edges without running the reserve. The
# remaining 24,672 bytes belong to the import, application and helper.
# Run both calls high in the frame without touching the reserved pages.
{
    printf '(apace 0)\n'
    cat "$p/import.apace"
    sed 's/(body /(body (use system @00000000000000000000000000000001) /' "$p/linux/tests/reserve.apace"
    sed '/(label indirect)/s/(body /(body (use reserve @07e2d60a3d733bb53099ced1cbe05196) /' "$p/linux/tests/calls.apace"
} > "$tmp/full"
compile "$tmp/full"
readelf -WS "$tmp/body.o" | grep -Eq '\.bss +NOBITS +[^ ]+ +[^ ]+ +20000000 '
run 217

# One extra byte takes another word. Independently, a single array over
# 256 MiB must still fail even when the total fits the process budget.
for edit in 's/268423120 9/268423121 9/' 's/268423120 7/268435457 7/;s/268423120 9/8192 9/'; do
    sed "$edit" "$tmp/full" > "$tmp/changed"
    status=0
    "$compiler" < "$tmp/changed" > "$tmp/product" 2> "$tmp/error" || status=$?
    test "$status" -eq 1 && test ! -s "$tmp/product" || exit 1
    od -An -tu1 "$tmp/error" | awk '
        { ok = NF == 9 && $1 == 4 && $6 == 8 && !$7 && !$8 && !$9 }
        END { exit !(NR == 1 && ok) }
    '
done
