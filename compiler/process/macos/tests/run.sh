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
    "$work/bridge" "$@" > "$work/out" 2> "$work/err" || status=$?
    test "$status" = "$(($# + 1))" || fail "Unexpected exit status $status"
    cmp "$work/out" "$work/expected"
    cmp "$work/err" /dev/null
}
check_run a b c <&-
printf 'left unread' > "$work/stream"
check_run a b < "$work/stream"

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
