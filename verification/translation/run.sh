#!/bin/sh
# Compare complete output streams from B with the original planner source.
set -eu
umask 077
export LC_ALL=C
keep=no
if [ "$#" -eq 1 ] && [ "$1" = --keep ]; then
    keep=yes
elif [ "$#" -ne 0 ]; then
    echo "Usage: $0 [--keep]" >&2
    exit 2
fi
cd "$(dirname "$0")/../.."
lab=verification/translation
tools=${APACE_AUTHOR_BUILD:-apps/author/.build}
if [ ! -x "$tools/compiler" ] || [ ! -x "$tools/author" ] || [ ! -x "$tools/check" ]; then
    echo 'Build apps/author with a native compiler first.' >&2
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-translation.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
sums() {
    if command -v sha256sum >/dev/null; then sha256sum "$@"
    else shasum -a 256 "$@"; fi
}

# Keep the exact tools, source, adapter, compiler inputs and images together.
mkdir "$work"/tools "$work"/fixtures "$work"/tests
cp "$tools/author" "$tools/check" "$tools/compiler" apps/author/apace-author "$work/tools"
export APACE_AUTHOR_BUILD="$work/tools"
a="$work/tools/apace-author"
cp "$lab"/native.apace "$lab"/lower.sed "$lab"/sha256sums "$lab"/run.sh "$work"
for name in base a b ab extended diamond; do
    cp "verification/fixtures/$name.apace" "$work/fixtures"
done
cp verification/tests/changed.apace verification/tests/late.apace "$work/tests"
(cd "$work" && sums -c sha256sums > /dev/null)
cat verification/core.apace "$lab/replay.apace" > "$work/replay.source"
"$a" canon "$work/replay.source" > "$work/replay.apace"
"$a" build "$work/replay.apace" "$work/replay"

project() {
    name=${1##*/}
    source="$work/$1.apace"
    "$work/tools/check" < "$source" > "$work/$name.verdict"
    printf '%s\n' "$2" | cmp - "$work/$name.verdict"

    # Copy the caller's own precondition into the batch admission test.
    admit=$(sed -n '2s/.* (require \(.*\)) (ensure .*/\1/p' "$source")
    case $admit in true|'(le sent size)') ;; *) echo 'Unsupported caller.' >&2; exit 1 ;; esac
    sed -f "$work/lower.sed" "$source" > "$work/adapted"
    sed "s/(or direct (le sent size))/(or direct $admit)/" "$work/native.apace" >> "$work/adapted"
    "$a" canon "$work/adapted" > "$work/$name.apace"
    "$a" build "$work/$name.apace" "$work/$name"
}

batch() {
    printf '%b' "\\0$2" > "$work/input"
    rc=0
    "$work/$1" < "$work/input" > "$work/bytes" 2> "$work/err" || rc=$?
    if [ "$rc" -ne 0 ] || [ -s "$work/err" ] || [ "$(wc -c < "$work/bytes")" -ne 4194304 ]; then
        echo "$1 batch $2 failed or returned an incomplete stream (status $rc)." >&2
        exit 1
    fi
}

compare() {
    { printf '%b' "\\0$1\\0$2"; cat "$work/bytes" "$3"; } > "$work/request"
    rc=0
    "$work/replay" < "$work/request" > "$work/out" 2> "$work/err" || rc=$?
}

diagnose() {
    awk -v variant="$1" '
        function show(n) {
            if (n == 0) return "outside"
            if (n == 256) return "none"
            if (n >= 512 && n < 768) return "some(" (n-512) ")"
            return "code " n
        }
        $1=="matched" && NF==7 {
            total=$4+$5
            expected=($4>$3 && variant!=2 ? 0 : total+int(variant==1)<=$3 ? 512+total : 256)
            printf "Input (%d, %d, %d), native %s, source %s, expected %s.\n", $3,$4,$5,show($6),show($7),show(expected)
            next
        }
        { print }
    ' "$work/err" >&2
}

sweep() {
    project "$1" "$2"
    accepted=0
    successes=0
    for part in 0 1 2 3 4 5 6 7; do
        batch "$name" "$part"
        compare "$3" "$part" "$source"
        # For each size s there are (s+1) cursors and (s+1)(s+2)/2
        # successful writes. A strict bound removes one per cursor.
        lo=$((32 * part))
        hi=$((lo + 32))
        cursors=$((16 * (lo + hi + 1)))
        calls=$((256 * cursors))
        writes=$(((hi*(hi+1)*(hi+2) - lo*(lo+1)*(lo+2)) / 6))
        case $3 in
            1) writes=$((writes - cursors)) ;;
            2) calls=2097152 ;;
        esac
        printf 'matched 2097152 %s %s\n' "$calls" "$writes" > "$work/expected"
        if [ "$rc" -ne 0 ] || [ -s "$work/err" ] || ! cmp "$work/expected" "$work/out"; then
            echo "$name batch $part disagrees with the evaluator or the arithmetic model." >&2
            diagnose "$3"
            exit 1
        fi
        accepted=$((accepted + calls))
        successes=$((successes + writes))
    done
    printf '%s  16777216 inputs, %d native calls, %d successes\n' "$name" "$accepted" "$successes" >> "$work/results"
    tail -n 1 "$work/results"
}

# Three input bytes invoke the compiled function directly, including for
# the invalid snapshots. A native fault must not produce a partial answer.
probe() {
    printf '%b' "$2" > "$work/input"
    printf '%b' "$4" > "$work/expected"
    rc=0
    "$work/$1" < "$work/input" > "$work/out" 2> "$work/err" || rc=$?
    if [ "$rc" -ne "$3" ] || [ -s "$work/err" ] || ! cmp "$work/expected" "$work/out"; then
        printf '%s probe %s returned status %s, expected %s\n' "$1" "$2" "$rc" "$3" >&2
        exit 1
    fi
}

disagreement() {
    compare "$1" "$2" "$work/$3.apace"
    test "$rc" = 1 && test ! -s "$work/out" || exit 1
    printf 'matched %s\n' "$4" | cmp - "$work/err"
}

sweep fixtures/base 'established 8421376 8421376' 0
sweep fixtures/a 'established 8421376 8421376' 0
sweep fixtures/b 'established 8421376 2829056' 0
sweep fixtures/diamond 'established 8421376 25264128' 0
sweep tests/changed 'established 8421376 8421376' 1
sweep fixtures/extended 'established 16777216 8421376' 2

project fixtures/ab 'refuted call_require 0 0 1 476 310 5592320'
project tests/late 'refuted ensure 6 3 4 184 0 1'
probe ab '\000\000\001' 68 ''
probe ab '\006\003\003' 0 '\002\006'
probe ab '\006\003\004' 68 ''
probe ab '\0377\0377\001' 68 ''
probe late '\006\003\004' 69 ''
probe base '\000\001\000' 68 ''
probe extended '\000\001\000' 0 '\001\000'
probe base '\010' 67 ''
probe base '\000\000\000\000' 64 ''

# Corrupt the final payload and change each side of the comparison in turn.
batch base 7
printf '\001' | dd of="$work/bytes" bs=1 seek=4194303 conv=notrunc 2>/dev/null
disagreement 0 7 fixtures/base '2097151 255 255 255 257 256'
batch base 0
disagreement 0 0 tests/changed '0 0 0 0 512 256'
disagreement 1 0 fixtures/base '0 0 0 0 512 512'
batch changed 0
disagreement 0 0 fixtures/base '0 0 0 0 256 512'
# No source after the batch. The replay adapter must reject the request.
rc=0
"$work/replay" < "$work/bytes" > "$work/out" 2> "$work/err" || rc=$?
test "$rc" = 67 && test ! -s "$work/out" && test ! -s "$work/err" || exit 1
echo 'Native fault probes and comparison controls passed.' >> "$work/results"
tail -n 1 "$work/results"

if [ "$keep" = yes ]; then
    (
        cd "$work"
        uname -srm > target
        if [ "$(uname -s)" = Darwin ]; then xcrun clang --version >> target; fi
        rm -f adapted bytes err expected input out request
        sums tools/* fixtures/* tests/* *.apace *.verdict replay.source replay lower.sed \
            target results run.sh base a b ab changed extended diamond late sha256sums > artifacts.sha256
    )
    trap - EXIT
    echo "Kept translation artifacts in $work"
fi
