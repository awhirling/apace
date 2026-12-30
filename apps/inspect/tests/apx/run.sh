#!/bin/sh
# Only the supplied inspector runs. The APX images remain input data.
set -eu
umask 077
export LC_ALL=C
usage() {
    echo "Usage: $0 PATH_TO_APX_INSPECTOR [--all-prefixes]" >&2
    exit 2
}
case $# in 1) ;; 2) [ "$2" = --all-prefixes ] || usage ;; *) usage ;; esac
[ -f "$1" ] && [ -x "$1" ] || usage
case $1 in /*) inspector=$1 ;; *) inspector=$PWD/$1 ;; esac
suite=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
fixtures=$suite/../../../../docs/fixtures
work=$(mktemp -d "${TMPDIR:-/tmp}/apx-inspect.XXXXXXXX")
work=$(CDPATH='' cd -P "$work" && pwd)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
xxd -r -p "$fixtures/reverse.apx.hex" > reverse
xxd -r -p "$fixtures/service/writer.apx.hex" > writer
test "$(wc -c < reverse)" -eq 1345
test "$(wc -c < writer)" -eq 331
printf 'Invalid APX image\n' > invalid
printf 'Unsupported APX image\n' > unsupported
: > empty

count=0
check() {
    case $2 in
        invalid|unsupported) status=1; output=empty; error=$2 ;;
        oversized) status=64; output=empty; error=empty ;;
        *) status=0; output=$2; error=empty ;;
    esac
    rc=0
    "$inspector" < "$1" > out 2> err || rc=$?
    if [ "$rc" != "$status" ] || ! cmp -s "$output" out || ! cmp -s "$error" err; then
        printf '%s: status %s, expected %s\n' "$3" "$rc" "$status" >&2
        diff -u "$error" err >&2 || :
        diff -u "$output" out | head -30 >&2
        exit 1
    fi
    count=$((count+1))
}
# Patches are byte offsets and little-endian hex strings, always applied
# to a fresh copy. The last optional pairs change other fields together.
patch() {
    cp "$image" edited
    while [ "$#" -gt 0 ]; do
        printf '%s' "$2" | xxd -r -p > bytes
        test "$(wc -c < bytes)" -eq "$((${#2} / 2))"
        dd if=bytes of=edited bs=1 seek="$1" conv=notrunc 2>/dev/null
        shift 2
    done
}
edit() {
    want=$1
    shift
    patch "$@"
    check edited "$want" "$image edit $*"
}
prefix() {
    if [ "$1" = 0 ]; then : > short; else head -c "$1" "$image" > short; fi
    check short invalid "$image truncated to $1 bytes"
}

for image in reverse writer; do
    check "$image" "$suite/$image.txt" "$image"
    if [ "${2:-}" = --all-prefixes ]; then
        size=$(wc -c < "$image")
        n=0
        while [ "$n" -lt "$size" ]; do prefix "$n"; n=$((n+1)); done
    else
        for n in 0 1 3 4 7 8 16 39 40 48 56 63 64 73 74; do prefix "$n"; done
        if [ "$image" = reverse ]; then prefix 1344
        else for n in 84 112 139 140 149 150 330; do prefix "$n"; done
        fi
    fi
    { cat "$image"; printf '\000'; } > extra
    check extra invalid "$image with trailing byte"
    edit invalid 0 00
    edit invalid 3 01
    for at in 4 8 12; do edit unsupported "$at" ffffffff; done
    edit invalid 16 ffffffff
    edit invalid 16 00000000
    # Every byte of every designated trap must be present.
    if [ "$image" = reverse ]; then text=64; else text=140; fi
    for i in 0 1 2 3 4 5 6 7 8 9; do edit invalid "$((text+i))" 00; done
done

image=reverse
edit unsupported 44 00000080
edit invalid 20 08000000
edit invalid 20 01050000
edit invalid 24 28
edit invalid 24 3d
edit invalid 24 04000010
edit invalid 28 00
edit invalid 28 0c
edit invalid 28 0820
edit invalid 32 19
edit invalid 32 40
edit invalid 36 ffffffff
edit invalid 40 ffffffff
# Both capacities fit without padding, but not after independent rounding.
edit invalid 24 28 36 01 40 01
sed 's/2 bytes   output up to 2 bytes/1 byte   output up to 4 bytes/;s/workspace 60/workspace 44/' \
    "$suite/reverse.txt" > expected
edit expected 24 2c 36 01 40 04
sed 's/text+485/text+486/;s/input up to 2/input up to 3/;s/stack 16/stack 8/' "$suite/reverse.txt" > expected
edit expected 20 e6010000 36 03 28 08
# Frame ends exactly at the workspace ceiling. No actual workspace is needed.
sed 's/text+485/text+1280/;s/workspace 60/workspace 268435456/;s/stack 16/stack 8192/' \
    "$suite/reverse.txt" > expected
edit expected 20 00050000 24 00000010 28 0020 32 ecffff0f
edit invalid 24 00000010 32 f0ffff0f
# Zero-length arrays still need three words. The entry can start immediately
# after the trap prefix, and text may end one byte later.
sed 's/text+485/text+10/;s/2 bytes/0 bytes/g;s/workspace 60/workspace 12/' "$suite/reverse.txt" > expected
patch 16 0b000000 20 0a000000 24 0c 32 00 36 00 40 00
head -c 75 edited > short
check short expected 'minimal exchange'
edit "$suite/reverse.txt" 104 02 689 00

image=writer
edit unsupported 32 02
edit unsupported 36 00000080
edit unsupported 40 02
for at in 20 24 28; do edit invalid "$at" 00000000; edit invalid "$at" ffffffff; done
edit invalid 20 e9ffff0f 76 00000010
edit invalid 24 01040000
edit invalid 28 01040000
edit invalid 44 00
edit invalid 44 05
edit invalid 48 01
edit invalid 48 ffffffff
edit invalid 52 00
edit invalid 44 08 52 07
edit invalid 72 0b
edit invalid 76 1c
edit invalid 80 00
edit invalid 100 0a
edit invalid 104 10
edit invalid 108 0c
edit invalid 128 bf
edit invalid 132 15
edit invalid 136 0820
# A wider slot is visible even though the message and site are unchanged.
sed 's/write\/0   up to 6/write\/0   up to 8/' "$suite/writer.txt" > expected
edit expected 44 08
sed 's/message 6 bytes/message 1 byte/;s/slot 0   up to 6 bytes/slot 0   up to 1 byte/' \
    "$suite/writer.txt" > expected
edit expected 20 01 52 01
# A new ID and offset are reported. Neither implies instruction validity.
sed 's/@be18/@0018/;s/10,52/10,53/;s/52,160/53,160/' "$suite/writer.txt" > expected
edit expected 56 00 100 35 150 00
# Check the exact file limit through EOF, including the final entry extent.
sed 's/191/16777076/g' "$suite/writer.txt" > expected
patch 16 74ffff00
truncate -s 16777216 edited
check edited expected 'exactly 16 MiB'
printf x >> edited
check edited oversized 'one over 16 MiB'

# Unused slots, shared slots, repeated resume IDs and distinct entry ranges.
image=generated
tables() {
    awk -v image="$image" -v slots="$1" -v sites="$2" -f "$suite/tables.awk" > expected
    test "$(wc -l < expected)" -eq "$((5+$1+2*$2))"
    check "$image" expected "$1 slots, $2 sites"
}
tables 2 1
edit unsupported 40 00
tables 1 2
tables 1024 1024
# Failures in the final rows must not leak a partial report.
last_slot=$((40+1023*8))
last_site=$((last_slot+1024*8))
last_entry=$((last_site+8+1025*28))
edit unsupported "$last_slot" 02
edit invalid "$last_site" 00040000
edit invalid "$((last_site+4))" 02
edit invalid "$((last_entry+16))" 0a000000
edit invalid "$((last_entry+24))" 08200000
printf 'APX inspector passed %s cases.\n' "$count"
