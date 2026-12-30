#!/bin/sh
# Check the same canonical inputs and reference answers on either compiler.
set -eu
umask 077
export LC_ALL=C
usage() {
    echo "Usage: $0 PATH_TO_COMPILER_B [BATCHES]" >&2
    exit 2
}
[ "$#" -ge 1 ] && [ "$#" -le 2 ] && [ -f "$1" ] && [ -x "$1" ] || usage
case $1 in
    /*) compiler=$1 ;;
    *) compiler=$PWD/$1 ;;
esac
batches=${2-1}
case $batches in ''|0*|*[!0-9]*) usage ;; esac
[ "$batches" -lt 2147483647 ] || usage
suite=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
TMPDIR=${TMPDIR:-/tmp}
case $TMPDIR in /*) ;; *) TMPDIR=$PWD/$TMPDIR ;; esac
export TMPDIR
work=$(mktemp -d "$TMPDIR/apace-conformance.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
host=$(uname -s)-$(uname -m)

build() {
    if ! "$compiler" < "$suite/$1.apace" > "$work/image" 2> "$work/err" || [ -s "$work/err" ]; then
        echo "Compiler failed on $1.apace. Diagnostic bytes follow." >&2
        od -An -tu1 "$work/err" >&2
        exit 1
    fi
    case $host in
        Darwin-arm64)
            mv "$work/image" "$work/$1.o"
            xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
                "$work/$1.o" -o "$work/$1"
            codesign --verify --strict "$work/$1" ;;
        Linux-x86_64) mv "$work/image" "$work/$1" ;;
        *) echo "Use Apple silicon or Linux x86-64." >&2; exit 1 ;;
    esac
    chmod 700 "$work/$1"
}

check() {
    rc=0
    "$work/$1" < "$work/input" > "$work/actual" 2> "$work/err" || rc=$?
    if [ "$rc" != "$2" ] || [ -s "$work/err" ]; then
        echo "$1 $3 returned $rc, expected $2 with empty stderr." >&2
        od -An -tu1 "$work/err" >&2
        exit 1
    fi
    if ! cmp "$work/expected" "$work/actual"; then
        echo "Wrong output for $1 $3." >&2
        if [ "$1" = packets ]; then
            cmp -l "$work/expected" "$work/actual" 2>/dev/null | awk 'NR == 1 {
                row = int(($1 - 1) / 14)
                printf "Input a=%d b=%d, output byte %d (zero-based).\n", int(row / 256), row % 256, ($1 - 1) % 14
                exit
            }' >&2
        fi
        exit 1
    fi
}

build packets
: > "$work/input"
: > "$work/expected"
check packets 0 empty
printf x > "$work/input"
check packets 67 truncated
batch=1
while [ "$batch" -le "$batches" ]; do
    (cd "$work" && awk -v input=input -v output=expected -v batch="$batch" -f "$suite/packets.awk")
    test "$(wc -c < "$work/input")" -eq 458752
    test "$(wc -c < "$work/expected")" -eq 917504
    check packets 0 "batch $batch"
    batch=$((batch + 1))
done
printf x >> "$work/input"
: > "$work/expected"
check packets 64 oversized

build order
cases=0
# All 40 placements. The final writes use bytes from the original input.
awk 'BEGIN {
    for (p = 0; p <= 4; p++) for (q = 0; q < 8; q++) {
        src = p q "01abcd"
        dst = substr(src, 1, p) "ABCD" substr(src, p + 5)
        dst = substr(dst, 1, q) substr(src, p + 1, 1) substr(dst, q + 2)
        print src, substr(src, p + 4, 1) substr(dst, 2)
    }
}' > "$work/placements"
test "$(wc -l < "$work/placements")" -eq 40
while read -r src dst; do
    printf %s "$src" > "$work/input"
    printf %s "$dst" > "$work/expected"
    check order 0 "$src"
    cases=$((cases + 1))
done < "$work/placements"

fault() {
    printf %s "$1" > "$work/input"
    : > "$work/expected"
    check order "$2" "$1"
    cases=$((cases + 1))
}
fault 4501abc 67
# The first bad offset wins over a later call, even for UINT32_MAX.
for offset in 5 6 7 8 :; do fault "${offset}810abcd" 71; done
# A put evaluates its value before checking its index. The call's precondition,
# postcondition, arithmetic and array errors must precede the bad second index.
fault 4810abcd 68
fault 4820abcd 69
for key in 3 4 5 6; do fault "48${key}0abcd" 70; done
fault 4770abcd 71
# The second index check comes before the other component's division.
fault 4800abcd 71
fault 4400abcd 70
fault 4401abcX 69
printf 'Compiler conformance passed on %s (%s packets and %s write-order cases).\n' \
    "$host" "$((batches * 65536))" "$cases"
