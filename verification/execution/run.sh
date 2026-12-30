#!/bin/sh
# Exercise the finite cases in docs/execution-examples.md on either target.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../.."
dir=verification/execution
a=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-execution.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

"$a" build "$dir/examples.apace" "$work/example"
"$a" scalar "$dir/examples.apace" id_step
# Keep the examples and the reversal function intact. Only the sweep exports run.
sed 's/(export run)/(export)/' "$dir/examples.apace" > "$work/combined"
sed '1d;s/(export run)/(export)/' docs/fixtures/reverse.apace >> "$work/combined"
cat "$dir/sweep.apace" >> "$work/combined"
"$a" build "$work/combined" "$work/sweep"

check() {
    printf '%b' "$2" > "$work/input"
    status=0
    "$work/$1" < "$work/input" > "$work/out" 2> "$work/err" || status=$?
    if [ "$status" != "$3" ] || [ -s "$work/err" ] || ! cmp "$work/expected" "$work/out"; then
        printf '%s on %s returned status %s, expected %s. Output begins with\n' "$1" "$2" "$status" "$3" >&2
        od -An -tu1 -N16 "$work/out" >&2
        cat "$work/err" >&2
        exit 1
    fi
}

probe() {
    printf '%b' "${4:-}" > "$work/expected"
    check "$1" "$2" "$3"
}

probe example '' 67
probe example d 0
probe example d0 0 '\0'
probe example d01 0
probe example d255 0 '\0377'
probe example d256 0
probe example d999 0
probe example d1x9 0
probe example d1234 67
probe example i0123456789abcdef0123456789abcdef 0 '\01'
probe example i0123456789abcdef0123456789abcdeF 0 '\0'
probe example i0123456789abcdef0123456789abcde 67
probe example i0123456789abcdef0123456789abcdef0 64
probe example 'a\012\024\036\01c' 0 '\012c\036\02'
probe example 'a\012\024\036\03c' 0
probe example 'a\012\024\036\04c' 68

# The native reader emits every accepted three-byte buffer and result.
# Generate the expected list in the other direction, starting at each value.
for padding in 0 57 255; do
    for width in 0 1 2 3; do
        if [ "$width" = 3 ] && [ "$padding" != 0 ]; then continue; fi
        awk -v pad="$padding" -v width="$width" 'BEGIN {
            for (value=0; value<256; value++) {
                digits=sprintf("%d",value)
                if (length(digits)!=width) continue
                printf "%s",digits
                for (i=width; i<3; i++) printf "%c",pad
                printf "%c",value
            }
        }' > "$work/expected"
        check sweep "\\0$width\\0$(printf '%03o' "$padding")" 0
    done
done
echo 'All 16,843,009 decimal prefixes and alternate padding checks passed.'

# The first 32 rows replace one digit. The last two rows exercise the
# accumulator with a previously rejected prefix and a valid prefix.
awk 'BEGIN {
    for (row=0; row<34; row++) for (byte=0; byte<256; byte++) {
        valid=byte>0 && index("0123456789abcdef", sprintf("%c",byte))!=0
        printf "%c",(row!=32 && valid)
    }
}' > "$work/expected"
check sweep '\04\0' 0
# The array sweeps return the number of matches before any failure, little-endian.
probe sweep '\05\0' 0 '\0\0\014\0'
probe sweep '\06\0' 0 '\0\0\03\0'
echo 'ID substitutions, append checks and all pure reversal inputs passed.'

# Both mutations must compile. The first overflows before returning an
# answer, and the second returns a value the contract disallows.
"$a" canon "$dir/examples.apace" > "$work/canonical"
sed 's/(and (eq acc 25) (gt digit 5))/false/' "$work/canonical" > "$work/overflow.apace"
sed 's/(and (gt length 1) (eq (at bytes 0) 48))/false/' "$work/canonical" > "$work/zero.apace"
"$a" build "$work/overflow.apace" "$work/overflow"
"$a" build "$work/zero.apace" "$work/zero"
probe overflow d256 70
probe zero d01 69
echo 'Decimal overflow and postcondition faults reproduced.'
