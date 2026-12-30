#!/bin/sh
# Run executable fixtures from compiler B on either target.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 1 ] || [ ! -d "$1" ]; then
    echo "Usage: $0 EXECUTABLE_DIRECTORY" >&2
    exit 2
fi
images=$1
tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-fixtures.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

# Keep NUL bytes in files. Check each reply separately, including both streams.
check_reply() {
    printf '%b' "$2" > "$tmp/input"
    printf '%b' "$3" > "$tmp/expected"
    status=0
    "$images/$1" < "$tmp/input" > "$tmp/output" 2> "$tmp/error" || status=$?
    if [ "$status" -ne "${4:-0}" ] || [ -s "$tmp/error" ] || ! cmp "$tmp/expected" "$tmp/output"; then
        printf '%s failed on "%s" (status %s, expected %s)\n' "$1" "$2" "$status" "${4:-0}" >&2
        od -An -v -tx1 "$tmp/error" >&2
        exit 1
    fi
}

for example in reverse reordered; do
    check_reply "$example" '' ''
    check_reply "$example" a a
    check_reply "$example" ab ba
    check_reply "$example" abc '' 64
done
check_reply bump '' ''
check_reply bump A B
check_reply bump '\0377' '\0'
check_reply bump ab '' 64
check_reply rotate abc bca
check_reply staged '\01A' 'A\01'
check_reply staged '\0A' '\0A'
check_reply staged '\02A' '' 67

check_reply table '\0A' '\0'
check_reply table '\01A' A
check_reply table '\0377A' '\0'
check_reply records '\0A' '\021'
check_reply records '\01A' A
check_reply records '\02A' '' 71
check_reply options '\0' '\0'
check_reply options '\01' '\01'
check_reply options '\02' '\02'
check_reply options '\03' '\0377'

# Little-endian words 0, 255, 256, 0x12345678 and 0xffffffff.
check_reply words '' '\0\0\0\0\0377\0\0\0\0\01\0\0\0170\0126\064\022\0377\0377\0377\0377'
check_reply reads abc '\0140'
check_reply borrow abcd '\0236bcd'
check_reply faults '\0' '\0201'
for n in 1 2 3 4 5 6; do
    check_reply faults "\\0$n" '' 70
done
