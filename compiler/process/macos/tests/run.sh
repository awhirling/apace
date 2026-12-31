#!/bin/sh
# Verify the opt-in ABI against the actual link template.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/../../../macos/tools.sh"
test "$#" -eq 1 || fail "Usage: $0 COMPILER_B"
case "$1" in /*) compiler=$1 ;; *) compiler="$PWD/$1" ;; esac
cd "$(dirname "$0")/../../../.."
target=compiler/process/macos
work=$(mktemp -d "${TMPDIR%/}/apace-process-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
"$target/build.sh" "$compiler" "$work/process"
sort compiler/process/import.apace "$target/tests/bridge.apace" > "$work/input"
compile "$work/process" "$work/input" "$work/bridge.o"
compile "$work/process" "$work/input" "$work/repeat.o"
cmp "$work/bridge.o" "$work/repeat.o"
nm -j "$work/bridge.o" > "$work/names"
sort "$work/names" > "$work/actual"
printf '%s\n' __exit _apace_frames _body _host _write > "$work/expected"
cmp "$work/expected" "$work/actual"

xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
    "$work/bridge.o" compiler/process/darwin.S -o "$work/bridge"
codesign --verify --strict "$work/bridge"
printf 'OK' > "$work/expected"
check_run() {
    status=0
    exe=$1
    shift
    "$exe" "$@" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = "$(($# + 1))" || fail "Unexpected exit status $status"
    cmp "$work/out" "$work/expected"
    cmp "$work/err" /dev/null
}
check_run "$work/bridge" a b c <&-
printf 'left unread' > "$work/stream"
check_run "$work/bridge" a b < "$work/stream"

# Chain two idle 160 MiB frames below the entry with use edges. Its
# unreachable alternative reserves 192 MiB minus 108 bytes of other slots.
# Read and write the live payload above 320 MiB without dirtying the pads.
reserve=compiler/process/linux/tests/reserve.apace
{
    sed 's/268423120/83886080/g;s/(body /(body (use another @08e2d60a3d733bb53099ced1cbe05196) /' "$reserve"
    sed 's/268423120/83886080/g;s/@07e2/@08e2/;s/(label reserve)/(label another)/
        s/(body /(body (use tail @403ee4a2bb1f8335c21c97f7d80e0a41) /' "$reserve"
    sed '/(label entry)/{
        s/(body /(body (use reserve @07e2d60a3d733bb53099ced1cbe05196) /
        s/(let payload /(if (eq used (u32 0)) (let payload /
        s/))$/ (pair (at (fill u8 201326484 7) (u32 42)) (pair (fill u8 0 0) (u32 0))))))/
    }' "$work/input"
} | sort > "$work/full"
compile "$work/process" "$work/full" "$work/full.o"
otool -l "$work/full.o" | awk '
    $1 == "sectname" { bss = $2 == "__bss" }
    bss && $1 == "size" && $2 == "0x0000000020000000" { ok = 1 }
    END { exit !ok }
'
xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
    "$work/full.o" compiler/process/darwin.S -o "$work/full-bin"
check_run "$work/full-bin" a b c d <&-

# A 256 MiB value fits when the other frames are small.
sed 's/201326484/268435456/;s/83886080/8192/g' "$work/full" > "$work/changed"
compile "$work/process" "$work/changed" "$work/value.o"

# Cross each limit independently by one byte.
for edit in 's/201326484/201326485/' 's/201326484/268435457/;s/83886080/8192/g'; do
    sed "$edit" "$work/full" > "$work/changed"
    status=0
    "$work/process" < "$work/changed" > "$work/out" 2> "$work/err" || status=$?
    test "$status" -eq 1 && test ! -s "$work/out" || fail "Expected frame rejection for $edit"
    od -An -tu1 "$work/err" | awk '
        NF { rows++; ok = NF == 9 && $1 == 4 && $6 == 8 && $7 == 0 && $8 == 0 && $9 == 0 }
        END { exit !(rows == 1 && ok) }
    '
done

# These are valid ordinary programs, but each violates the process ABI.
reject() {
    sed "$1" "$work/input" > "$work/changed"
    compile "$compiler" "$work/changed" "$work/ordinary.o"
    status=0
    "$work/process" < "$work/changed" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = 1 && test ! -s "$work/out" && test "$(wc -c < "$work/err")" -eq 9 ||
        fail "Expected rejection for $1"
}
reject 's/@00000000000000000000000000000001/@00000000000000000000000000000002/g'
reject '/(label system)/s/(data /(bytes /'
reject '/(label system)/s/4294967295/4294967294/'
reject 's/(input (array u8 0))/(input (array u8 1))/'
reject 's/(pair (array u8 0) u32)/(pair (array u8 1) u32)/;s/(fill u8 0 0)/(fill u8 1 0)/'
echo 'Apple silicon process compiler checks passed.'
