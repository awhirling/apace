#!/bin/sh
# Replay the pinned source as data. No emitted code runs and no stream is opened.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/provider-evidence
queue=docs/fixtures/provider/queue.apace
author=apps/author/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/provider-evidence.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Bind the expected subject independently of every APV. The source evaluator
# supports only this graph and the three reviewed, type-checked variations.
entry=@9eb25f149e912865f11bd4d2933160a4
base=hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7
byte=h53284c75e8f2eca8a40d9cd4626531b056d7c4cbe2e982906a1336ee84d3dd72
count=h424d1d4a08d6f19cd869a83eabc037c37cd52aaa623ed5d9b5bed87777f9d06e
watch=hf1270731d2f16c9a4f3a4763a6dadd1c9043084911050b12e10f8a368d9d683e

pin() {
    test "h$(openssl dgst -sha256 -r "$1" | awk '{print $1}')" = "$2"
    "$author" check "$1" >/dev/null
}
"$author" canon "$queue" > "$work/$base"
pin "$work/$base" "$base"
for edit in byte count watch; do
    case "$edit" in
        byte) subject=$byte ;;
        count) subject=$count ;;
        watch) subject=$watch ;;
    esac
    "$author" change "$queue" < "$dir/$edit.change" > "$work/$subject"
    pin "$work/$subject" "$subject"
done

replay() {
    subject=$1
    shift
    test "$#" -le 16 || return 1
    # Keep other files eligible when one fails the outer byte limits.
    for file do
        shift
        if test "$(wc -c < "$file")" -le 4096 &&
           test "$(tail -c 1 "$file" | wc -l)" -eq 1 &&
           test "$(tr -d '\012\040-\176' < "$file" | wc -c)" -eq 0; then
            set -- "$@" "$file"
        fi
    done
    awk -v entry="$entry" -v digest="$subject" -f "$dir/source.awk" \
        -f "$dir/queue.awk" -f "$dir/evidence.awk" "$work/$subject" "$@"
}
expect() {
    expected=$1
    shift
    actual=$(replay "$@")
    if test "$expected" != "$actual"; then
        printf 'Expected %s, got %s for %s\n' "$expected" "$actual" "$*" >&2
        exit 1
    fi
}

all=$dir/queue.apv
ok='established 2828/2828'
empty='unknown 0/2828 advance 1'
expect "$ok" "$base" "$all"
expect "$empty" "$base"
expect "$empty" "$byte" "$all"

# Keep incomplete coverage. A bad argument does not refute the provider.
sed '/(for (arm))/d' "$all" > "$work/partial"
sed -n '1p; /(for (arm))/p' "$all" > "$work/arm"
expect 'unknown 2804/2828 arm' "$base" "$work/partial"
expect "$ok" "$base" "$work/arm" "$work/partial"
sed 's/queue prior b0 b1 b2/queue prior b0 b1 b1/' "$all" > "$work/wrong"
expect 'unknown 2816/2828 advance 3' "$base" "$work/wrong"
expect "$ok" "$base" "$work/wrong" "$all"
sed '/(for (framing))/d' "$all" > "$work/partial"
expect 'unknown 720/2828 framing' "$base" "$work/partial"

# Reject duplicate or noncanonical records, trailing data and the wrong entry.
{ cat "$all"; tail -1 "$all"; } > "$work/bad"
expect "$empty" "$base" "$work/bad"
sed 's/reply 0 1/reply 0 01/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
sed 's/(entry @9/(entry @8/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
sed 's/(model queue_write 0)/(model queue_write 1)/' "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
head -c "$(($(wc -c < "$all")-1))" "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
cat "$all" "$all" "$all" "$all" > "$work/bad"
expect "$empty" "$base" "$work/bad"
{ cat "$all"; printf '\000\n'; } > "$work/bad"
expect "$empty" "$base" "$work/bad"
expect "$ok" "$base" "$work/bad" "$all"

# Even a matching header cannot make the good proof cover an edited source.
sed "s/$base/$byte/" "$all" > "$work/attempt"
expect 'unknown 2774/2828 advance 1' "$byte" "$work/attempt"
expect 'refuted advance 3' "$byte" "$work/attempt" "$dir/byte.apv"
expect 'refuted advance 2' "$count" "$dir/count.apv"
expect 'refuted arm' "$watch" "$dir/watch.apv"
sed 's/107 33 0/107 34 0/' "$dir/byte.apv" > "$work/invented"
expect "$empty" "$byte" "$work/invented"
sed 's/(drain) //' "$dir/watch.apv" > "$work/invented"
expect "$empty" "$watch" "$work/invented"
sed 's/(drain) (arm)/(arm) (arm)/' "$dir/watch.apv" > "$work/invented"
expect "$empty" "$watch" "$work/invented"
sed 's/(for (arm))/(for (consume))/' "$dir/watch.apv" > "$work/invented"
expect "$empty" "$watch" "$work/invented"
printf 'APV 2 queue replay passed 2,828 symbolic cases, partial proofs and three counterexamples.\n'
