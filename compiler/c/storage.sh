#!/bin/sh
# Read the fixed layouts emitted by C, before linking. Both build hosts are little endian.
set -eu
export LC_ALL=C
usage() {
    echo "Usage: $0 C_IMAGE [MAX_WRITABLE_BYTES]" >&2
    exit 2
}
[ "$#" -ge 1 ] && [ "$#" -le 2 ] && [ -f "$1" ] || usage
if [ "$#" = 2 ]; then
    case $2 in ''|*[!0-9]*) usage ;; esac
fi

# Check the expected writable segment/section before reading its size. This
# is a build check for our own output, not an inspector for arbitrary files.
header() {
    od -An -v -tx1 -j "$1" -N "$2" < "$image" | tr -d '[:space:]'
}
image=$1
case $(header 0 4) in
    7f454c46)
        # ELF64, second program header is PT_LOAD with PF_R | PF_W.
        test "$(header 4 2)" = 0201 && test "$(header 120 8)" = 0100000006000000 || usage
        offset=160 ;;
    cffaedfe)
        # Mach-O arm64 object, second section is __DATA,__bss.
        test "$(header 4 12)" = 0c0000010000000001000000 &&
            test "$(header 184 6)" = 5f5f62737300 &&
            test "$(header 200 7)" = 5f5f4441544100 || usage
        offset=224 ;;
    *) usage ;;
esac
test "$(header "$((offset + 4))" 4)" = 00000000 || usage
bytes=$(od -An -tu4 -j "$offset" -N 4 < "$image" | tr -d '[:space:]')
case $bytes in ''|*[!0-9]*) usage ;; esac
if [ "$#" = 2 ] && ! awk -v need="$bytes" -v budget="$2" 'BEGIN { exit !(need <= budget + 0) }'; then
    echo "Needs $bytes bytes of writable storage, above the $2 byte budget." >&2
    exit 1
fi
printf '%s\n' "$bytes"
