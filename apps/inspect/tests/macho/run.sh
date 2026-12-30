#!/bin/sh
# The inspector reads synthetic Mach-O data. No fixture is linked or run.
set -eu
umask 077
export LC_ALL=C
usage() {
    echo "Usage: $0 INSPECTOR [--all-prefixes]" >&2
    exit 2
}
case $# in 1) ;; 2) [ "$2" = --all-prefixes ] || usage ;; *) usage ;; esac
[ -f "$1" ] && [ -x "$1" ] || usage
case $1 in /*) inspector=$1 ;; *) inspector=$PWD/$1 ;; esac
suite=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/macho-inspect.XXXXXXXX")
work=$(CDPATH='' cd -P "$work" && pwd)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
awk -v image=object -f "$suite/fixtures.awk"
awk -v image=executable -f "$suite/fixtures.awk"
test "$(wc -c < object)" -eq 328
test "$(wc -c < executable)" -eq 296
cat > object.txt <<'EXPECTED'
Mach-O 64   arm64   object
__TEXT,__text   file+288   8 bytes   1 relocation
__DATA,__bss   zero-fill   1 byte   0 relocations
EXPECTED
cat > executable.txt <<'EXPECTED'
Mach-O 64   arm64   executable   entry file+288
__TEXT,__text   file+288   8 bytes   0 relocations
EXPECTED
: > empty
printf 'Invalid Mach-O input\n' > invalid
printf 'Unsupported Mach-O input\n' > unsupported
count=0
check() {
    case $2 in
        invalid|unsupported) status=1; output=empty; error=$2 ;;
        *) status=0; output=$2; error=empty ;;
    esac
    rc=0
    "$inspector" < "$1" > out 2> err || rc=$?
    if [ "$rc" != "$status" ] || ! cmp -s "$output" out || ! cmp -s "$error" err; then
        printf '%s returned %s, expected %s\n' "$3" "$rc" "$status" >&2
        diff -u "$error" err >&2 || :
        diff -u "$output" out | head -30 >&2
        exit 1
    fi
    count=$((count + 1))
}
# Apply byte offsets and little-endian hex fields to a fresh private copy.
edit() {
    want=$1
    shift
    label="$image edit $*"
    cp "$image" changed
    while [ "$#" -gt 0 ]; do
        printf '%s' "$2" | xxd -r -p > bytes
        test "$(wc -c < bytes)" -eq "$((${#2} / 2))"
        dd if=bytes of=changed bs=1 seek="$1" conv=notrunc 2>/dev/null
        shift 2
    done
    test "$(wc -c < changed)" -eq "$(wc -c < "$image")"
    check changed "$want" "$label"
}
prefix() {
    head -c "$1" "$image" > short
    check short invalid "$image truncated to $1 bytes"
}
for image in object executable; do
    check "$image" "$image.txt" "$image"
    size=$(wc -c < "$image")
    # The combined reader dispatches only after the four-byte magic.
    if [ "${2:-}" = --all-prefixes ]; then
        n=4
        while [ "$n" -lt "$size" ]; do prefix "$n"; n=$((n + 1)); done
    else
        for n in 4 8 16 31 32 39 103 176 256 287 288 295; do prefix "$n"; done
        if [ "$image" = object ]; then
            for n in 296 303 319 320 327; do prefix "$n"; done
        fi
    fi
    edit unsupported 4 07000001
    edit unsupported 12 06000000
    # Command count, total length and per-command size must agree.
    edit invalid 16 00000000
    edit invalid 16 ffffffff
    edit invalid 20 ffffffff
    edit invalid 20 08010000
    edit invalid 36 00000000
    edit invalid 36 f8ffffff
done

image=object
# Segment and section file/VM bounds, including their high words.
edit invalid 16 01000000
edit invalid 36 e0000000
edit invalid 64 08
edit invalid 72 ffffffff
edit invalid 76 01
edit invalid 80 07
edit invalid 84 01
edit invalid 96 ffffffff
edit invalid 136 01
edit invalid 140 01
edit invalid 144 ffffffff
edit invalid 148 01
edit invalid 152 21010000
edit invalid 156 20
edit invalid 216 09
edit invalid 224 02
# Both 16-byte names must print unambiguously as a single report row.
for offset in 104 120; do
    for byte in 00 0a 1b 2c 7f ff; do edit invalid "$offset" "$byte"; done
    edit invalid "$((offset + 7))" 78
done
sed 's/__text/__section_012345/' object.txt > expected
edit expected 104 5f5f73656374696f6e5f303132333435
# A relocation occupies eight bytes, a symbol sixteen. Each table may
# end exactly at EOF. Crossing that boundary must suppress the entire report.
{ cat object; dd if=object bs=1 skip=296 count=8 2>/dev/null; } > move-relocation
image=move-relocation
edit object.txt 160 48010000
edit invalid 160 49010000
edit invalid 164 ffffffff
{ cat object; dd if=object bs=1 skip=304 count=16 2>/dev/null; } > move-symbol
image=move-symbol
edit object.txt 272 48010000
edit invalid 272 49010000
edit invalid 276 ffffffff
image=object
edit invalid 280 41010000
edit invalid 284 09000000

image=executable
# The skipped command is ordinary, its size must still be aligned and fit.
edit invalid 260 04
edit invalid 260 0c
edit invalid 260 30000000
# Check LC_MAIN independently of the segment containing the entry.
edit invalid 264 77070000
edit invalid 268 10
edit invalid 272 28010000
edit invalid 276 01
edit invalid 164 01
edit invalid 212 00
sed 's/entry file+288/entry file+292/' executable.txt > expected
edit expected 272 24010000

table() {
    awk -v image=table -v commands="$1" -v sections="$2" -f "$suite/fixtures.awk" > expected
    test "$(wc -c < table)" -eq "$((32 + 8*($1 - 1) + 72 + 81*$2))"
    check table "$3" "$1 commands and $2 sections"
}
table 1 0 invalid
table 1 1 expected
table 1024 1024 expected
table 1 1025 invalid
table 1025 1 invalid
echo "Mach-O inspector passed $count cases."
