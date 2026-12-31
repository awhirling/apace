#!/bin/sh
# Run the shared compiler fixtures, reproduce the Linux tools, and exercise ARM64.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/../tools.sh"

if test "$#" -ne 1 || ! test -f "$1" || ! test -x "$1"; then
    echo "Usage: $0 PATH_TO_MAC_COMPILER" >&2
    exit 2
fi
test "$host" = Darwin-arm64 || fail 'Run the target checks on Apple silicon.'
case "$1" in /*) compiler=$1 ;; *) compiler="$PWD/$1" ;; esac
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR%/}/apace-mac-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
check_inputs

# Keep each status, stdout and stderr comparison independent, including NULs.
expect_files() {
    status=0
    "$work/$1" > "$work/out" 2> "$work/err" || status=$?
    label=${5:-$1}
    test "$status" = "$2" || fail "$label exited $status, expected $2"
    cmp "$3" "$work/out" || fail "Unexpected stdout from $label"
    cmp "$4" "$work/err" || fail "Unexpected stderr from $label"
}

expect() {
    printf '%b' "${3:-}" > "$work/expected"
    printf '%b' "${4:-}" > "$work/expected-err"
    expect_files "$1" "$2" "$work/expected" "$work/expected-err" "${5:-$1}"
}

# Input is one byte in decimal followed by an optional string.
sample() {
    printf '%b%s' "\\0$(printf '%03o' "$2")" "${5:-}" > "$work/input"
    expect "$1" "$3" "${4:-}" "${6:-}" "$1 on input $2" < "$work/input"
}

echo 'Checking compiler diagnostics and executable fixtures'
compiler/tests/diagnostics.sh "$compiler"
for source in $fixtures; do
    name=${source##*/}
    compile "$compiler" "$source.apace" "$work/$name.o"
    link_mac "$work/$name"
done
compiler/tests/fixtures.sh "$work"
expect_files inspect 0 apps/inspect/tests/expander.txt /dev/null < bootstrap/seed/0/expander.elf

echo 'Reproducing the original Linux plans, seed executables and B2'
seed="$PWD/bootstrap/seed/0"
compile "$work/planner" bootstrap/planner.apace "$work/planner.plan"
cmp "$seed/planner.plan" "$work/planner.plan"
compile "$work/planner" bootstrap/expander.apace "$work/expander.plan"
compile "$work/expander" "$work/planner.plan" "$work/planner.elf"
# Check both planner.elf and expander.plan before expanding the second plan.
(cd "$work" && check_sums "$seed/products.sha256")
compile "$work/expander" "$work/expander.plan" "$work/expander.elf"
cmp "$seed/expander.elf" "$work/expander.elf"
compile "$work/b" compiler/b.apace "$work/b2"
check_product "$b2_hash" b2

# The borrowed inputs in alter and the selected result at the caller take
# different copy paths. Keep both versions live and observe every byte.
# Cover every tail after two groups, plus the high half of the loop count.
echo 'Checking aggregate copies and all sixteen tail lengths'
: > "$work/no-error"
for words in 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 1048577; do
    bytes=$((words * 4 - 1))
    sed "s/(array u8 1011)/(array u8 $bytes)/g" "$mac/tests/transfers.apace" > "$work/copy.apace"
    compile "$compiler" "$work/copy.apace" "$work/copy.o"
    link_mac "$work/copy"
    awk -v n="$((bytes - 3))" 'BEGIN {
        text = "abcdefg0123456789"
        while (length(text) < 1024) text = text text
        for (; n >= length(text); n -= length(text)) printf "%s", text
        printf "%s", substr(text, 1, n)
    }' > "$work/middle"
    for route in 0 1; do
        if test "$route" = 0; then prefix='\000B'; expected=ZZ; else prefix=AB; expected=ZB; fi
        { printf '%b' "$prefix"; cat "$work/middle"; printf Z; } > "$work/input"
        { printf '%s' "$expected"; cat "$work/middle"; printf '%%'; } > "$work/result"
        expect_files copy 0 "$work/result" "$work/no-error" "$words words, route $route" < "$work/input"
    done
done

# Exercise each byte and word tail with an initializer chosen at runtime.
# The final case needs a loop counter larger than one 16-bit immediate.
echo 'Checking byte and word fills across all tails'
printf 'Z' > "$work/input"
for bytes in 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 \
             48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64 8192 2097201; do
    words=$((bytes / 4))
    sed "s/u8 1011/u8 $bytes/g;s/u32 251/u32 $words/g" "$mac/tests/fills.apace" > "$work/fill.apace"
    compile "$compiler" "$work/fill.apace" "$work/fill.o"
    link_mac "$work/fill"
    awk -v n="$bytes" 'BEGIN {
        z = "Z"
        while (length(z) < 1024) z = z z
        for (; n >= length(z); n -= length(z)) printf "%s", z
        printf "%s", substr(z, 1, n)
    }' > "$work/result"
    expect_files fill 0 "$work/result" "$work/no-error" "$bytes bytes, $words words" < "$work/input"
done

echo 'Checking ARM64 target fixtures'
mkdir "$work/target"
for name in branches layout registers speed frontend exits updates aliases accumulate \
            memory partial output append scalars flow words; do
    source="$mac/tests/$name.apace"
    case "$name" in
        branches|layout) set -- "$mac/arm64.apace" "$mac/layout.apace" "$mac/memory.apace" ;;
        registers|speed) set -- "$mac/arm64.apace" "$mac/layout.apace" "$mac/memory.apace" "$mac/optimize.apace" ;;
        frontend) set -- "$mac/frontend.apace" ;;
        *) set -- ;;
    esac
    if test "$#" -gt 0; then
        sort -k2,2 "$source" "$@" > "$work/target/$name.apace"
        source="$work/target/$name.apace"
    fi
    compile "$compiler" "$source" "$work/target/$name.o"
    link_mac "$work/target/$name"
done
for name in branches layout registers speed; do expect "target/$name" 0 < /dev/null; done
# Log bounds (1-4) and overflowing byte-fill padding (5-6) must fail before arithmetic.
for key in 1 2 3 4 5 6; do sample target/layout "$key" 68; done
expect target/frontend 0 < "$mac/tests/tokens.txt"

sample target/exits 0 0 '\0'
sample target/exits 1 1 '' '' '\01'
sample target/exits 64 64 '' x
expect target/exits 65 <&-
for code in 66 67 68 69 70 71; do sample target/exits "$code" "$code"; done

sample target/updates 15 0 'compiler checks!\0\0\0\0'
sample target/aliases 0 0 BACEE
sample target/aliases 2 0 aABEe
sample target/aliases 5 71
sample target/aliases 6 71
sample target/accumulate 0 0 ABCDEFGH
sample target/accumulate 1 71
sample target/accumulate 2 70
expect target/memory 0 ABCDEFGHI < /dev/null
# An extra binding to bundle adds a graph edge, but no second call site.
sed 's/(use bundle \(@[a-f0-9]*\))/(use spare \1) &/' "$mac/tests/memory.apace" > "$work/unused.apace"
grep -q '(use spare ' "$work/unused.apace"
compile "$compiler" "$work/unused.apace" "$work/unused.o"
cmp "$work/target/memory.o" "$work/unused.o"
expect target/partial 0 'A\0\0' < /dev/null

sample target/output 0 0 ABC
sample target/output 1 1 '' '' ABC
sample target/output 2 0
sample target/output 3 66
printf '\004' > "$work/input"
{ printf ABC; dd if=/dev/zero bs=4095 count=1 2>/dev/null; printf Z; } > "$work/full"
expect_files target/output 0 "$work/full" /dev/null < "$work/input"

sample target/append 0 0 A
sample target/append 1 68
sample target/append 2 68
sample target/append 3 69

sample target/scalars 0 0 A A
for key in 1 2 3 4 5 6 7 8 9 10 11; do
    case "$key" in
        1) code=68 ;;
        2) code=69 ;;
        8) code=71 ;;
        *) code=70 ;;
    esac
    sample target/scalars "$key" "$code" '' A
done

key=0
for answer in B A B B B B B B B A A A B A B A; do
    sample target/flow "$key" 0 "$answer" ABCD
    key=$((key + 1))
done
for key in 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31; do
    case "$key" in
        16) code=67 ;;
        17) code=68 ;;
        18) code=69 ;;
        19|21|24|26|30|31) code=70 ;;
        *) code=71 ;;
    esac
    sample target/flow "$key" "$code" '' ABCD
done

key=0
for answer in ABCDXXXX XABCDXXX XXABCDXX XXXABCDX XXXXABCD; do
    sample target/words "$key" 0 "$answer"
    key=$((key + 1))
done
sample target/words 5 71
sample target/words 6 71
sample target/words 7 68
sample target/words 8 71
echo 'macOS compiler tests passed'
