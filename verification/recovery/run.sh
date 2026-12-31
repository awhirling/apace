#!/bin/sh
# Run the real writer and a test copy that stops on either side of rename.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -x "$1/bin/apace-process" ]; then
    echo "Usage: $0 APACE_TOOLKIT" >&2
    exit 2
fi
kit=$(CDPATH='' cd -P "$1" && pwd)
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/writer.XXXXXXXX")
tmp=$(CDPATH='' cd -P "$tmp" && pwd)
child=
cleanup() {
    if [ -n "$child" ]; then kill -KILL "$child" 2>/dev/null || :; fi
    rm -rf "$tmp"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
a=$kit/bin/apace-author
p=$kit/bin/apace-process
writer=$tmp/writer
cat "$here/writer.apace" "$kit/lib/process/lib/library.apace" > "$tmp/source"
"$p" --check "$tmp/source"
"$p" "$tmp/source" "$writer"

# The test worker reports the boundary and waits for one byte. A killed
# worker cannot catch the signal, clean up a staged file or unlock itself.
"$a" focus "$tmp/source" install > "$tmp/focus"
base=$(awk 'NR==1 {print $2}' "$tmp/focus")
"$a" change "$tmp/source" > "$tmp/test" <<EOF
(change $base
  (add (fn gate (export)
    (contract (in (mark u8)) (out bool) (require true) (ensure true))
    (body
      (and (call io_write (u32 1) (put (put (fill u8 8192 0) 0 mark) 1 10) (u32 2))
        (eq (second (call io_read (u32 0) (u32 1))) (u32 1))))))
  (set install
    (body
      (and (call gate 66)
      (and (call io_move dir (bytes 8192 "next") dir name (u32 1))
      (and (call gate 65) (call io_sync dir)))))))
EOF
"$p" --canonical "$tmp/test" "$tmp/paused"
mkfifo "$tmp/advance" "$tmp/mark"
printf 'ok=12\nok=13\n' > "$tmp/stream"

fail() { echo "$PWD: $*" >&2; exit 1; }

expect() {
    wanted=$1
    shift
    rc=0
    "$writer" "$@" > "$tmp/out" || rc=$?
    [ "$rc" = "$wanted" ] || fail "$* returned $rc, expected $wanted"
    [ ! -s "$tmp/out" ] || fail "unexpected output from $*"
}
reply() {
    printf '%s\n' "$1" > "$tmp/expected"
    shift
    "$writer" "$@" > "$tmp/out"
    cmp "$tmp/expected" "$tmp/out" || fail "wrong receipt for $*"
}
stream() {
    "$writer" show > "$tmp/out"
    dd if="$tmp/stream" bs=1 count="$1" 2>/dev/null | cmp - "$tmp/out"
    dd if=state/provider bs=1 count="$1" 2>/dev/null | cmp - "$tmp/out"
}
ledger() {
    got=$(od -An -tu1 -j42 -N6 state/host | awk '{$1=$1;print}')
    [ "$got" = "$*" ] || fail "ledger $got, expected $*"
}
# Odd numbers stop before rename. Even numbers stop after it, before sync.
stop_at() {
    target=$1
    shift
    "$tmp/paused" "$@" < "$tmp/advance" > "$tmp/mark" &
    child=$!
    exec 3> "$tmp/advance" 4< "$tmp/mark"
    step=1
    while IFS= read -r mark <&4; do
        if [ $((step % 2)) = 1 ]; then [ "$mark" = B ]; else [ "$mark" = A ]; fi
        if [ "$step" = "$target" ]; then return; fi
        printf x >&3
        step=$((step + 1))
    done
    fail "worker did not reach gate $target for $*"
}
crash() {
    kill -KILL "$child"
    wait "$child" 2>/dev/null && fail 'expected interrupted worker'
    child=
    exec 3>&- 4<&-
}
fresh() {
    mkdir "$tmp/$1"
    cd "$tmp/$1"
    expect 0 init
}

# The 20 restart points in docs/fixtures/recovery. While pending, a single
# identical intent can conceal zero, one, two or three published bytes.
for head in 0 1; do
    if [ "$head" = 0 ]; then
        id=d number=100 text=12 last=e newline=f cursor=3
    else
        id=j number=106 text=13 last=k newline=l cursor=9
    fi
    for n in 0 1 2 3; do
        if [ "$n" = 0 ]; then gates=3; room=3; else gates='4 6 8'; room=$n; fi
        for gate in $gates; do
            fresh "$head-$n-$gate"
            reply 3 a ok=12 3
            if [ "$head" = 1 ]; then reply 3 d 12 3; reply 3 g ok=13 3; fi
            stop_at "$gate" "$id" "$text" "$room"
            crash
            end=$((cursor+n))
            stream "$end"
            case "$gate" in
                3|4) ledger "$cursor" 1 "$cursor" 3 0 "$number" ;;
                6) ledger "$cursor" 2 "$end" 0 "$n" "$number" ;;
                8) ledger "$end" 0 "$end" 0 0 0 ;;
            esac
            ls -di state/provider > prior
            if [ "$gate" = 8 ]; then expect 0 recover; else reply "$room" recover; fi
            if [ "$n" != 0 ]; then ls -di state/provider | cmp prior -; fi
            end=$((cursor+room))
            ledger "$end" 0 "$end" 0 0 0
            stream "$end"
            ls -di state/host state/provider > prior
            expect 0 recover
            reply "$room" "$id" "$text" 3
            expect 65 "$id" XX 3
            ls -di state/host state/provider | cmp prior -
            case "$room" in
                1) reply 2 "$last" "${text#?}" 3 ;;
                2) reply 1 "$newline" '' 3 ;;
            esac
            stream $((cursor+3))
            ledger $((cursor+3)) 0 $((cursor+3)) 0 0 0
        done
    done
done

# Lose the same worker repeatedly. Neither the old nor the new caller can
# start different work while an intent is outstanding.
fresh repeated
stop_at 1 a ok=12 3
expect 75 a ok=12 3
expect 75 recover
crash
expect 0 recover
stream 0
stop_at 2 a ok=12 3
crash
expect 65 a ok=13 3
expect 65 d 12 2
stop_at 1 recover
crash
printf torn > state/next
stop_at 2 a ok=12 1
expect 75 a ok=12 1
expect 75 b k=12 1
crash
stream 1
ledger 0 1 0 6 0 97
ls -di state/provider > prior
for gate in 1 1 2 1 2; do
    stop_at "$gate" recover
    crash
    stream 1
    ls -di state/provider | cmp prior -
done
expect 0 recover
ledger 1 0 1 0 0 0
reply 1 a ok=12 3
reply 3 b k=12 3
reply 2 e 2 2
reply 3 g ok=13 3
reply 3 j 13 3
reply 1 a ok=12 3
stream 12
ledger 12 0 12 0 0 0

# A failed replacement or a lost reply is recoverable from the same files.
fresh failure
stop_at 2 a ok=12 2
crash
cp state/host intent
mkdir state/next
expect 74 recover
rmdir state/next
stream 0
stop_at 2 a ok=12 2
crash
cmp intent state/host
stream 2
reply 2 recover
rc=0
"$writer" c =12 2 >&- || rc=$?
[ "$rc" = 74 ] || fail 'expected failed reply'
reply 2 c =12 3
stream 4
ledger 4 0 4 0 0 0

# No recovery may turn missing data, an interrupted init, a stale checkpoint,
# a partial request or a mismatched receipt into a fresh write.
unknown() {
    expect 65 recover
    expect 65 d 12 3
    expect 65 show
}
mkdir "$tmp/incomplete"
cd "$tmp/incomplete"
unknown
stop_at 2 init
crash
unknown
expect 74 init
[ ! -e state/host ]

fresh invalid
cp state/host empty
reply 3 a ok=12 3
cp state/host idle
cp state/provider before
stop_at 4 d 12 1
crash
cp state/host pending
cp state/provider applied
expect 65 a ok=12 3
expect 65 d 13 3
expect 65 e 2 3
cmp pending state/host
cmp applied state/provider
for image in host provider; do
    file=state/$image
    mv "$file" original
    unknown
    [ ! -e "$file" ]
    ln -s ../original "$file"
    unknown
    [ -L "$file" ]
    rm "$file"
    ln original "$file"
    unknown
    rm "$file"
    dd if=original of="$file" bs=1 count=71 2>/dev/null
    unknown
    cat original > "$file"
    printf x >> "$file"
    unknown
    for offset in 0 28 29 30 42 43 44 45 46 47 48 51 60 63 71; do
        cat original > "$file"
        printf '\377' | dd of="$file" bs=1 seek="$offset" conv=notrunc 2>/dev/null
        cp "$file" damaged
        unknown
        cmp "$file" damaged
    done
    mv original "$file"
done
# The last acceptance must be released and carry the original outcome.
printf '\000' | dd of=state/provider bs=1 seek=63 conv=notrunc 2>/dev/null
unknown
cp applied state/provider
cp idle state/host
unknown
cp pending state/host
stop_at 2 recover
crash
cp state/host recorded
cp before state/provider
unknown
cp applied state/provider
reply 1 recover
reply 2 e 2 2
cp state/host committed
for prior in empty pending recorded; do
    cp "$prior" state/host
    unknown
    cmp "$prior" state/host
done
cp committed state/host
stream 6
fresh foreign
cp "$tmp/invalid/state/"* state/
unknown

# Use all twelve IDs. Each exact retry returns the original one-byte outcome
# even if the destination now has room for three.
fresh full
expect 64
expect 64 initx
expect 64 a ok=12 0
expect 64 a ok=12 4
expect 64 a ok=12 11
expect 64 aa ok=12 1
expect 64 m ok=12 1
expect 65 a 'ok=12
' 1
expect 65 a ok=1 1
expect 65 b k=12 1
set -- a ok=12 b k=12 c =12 d 12 e 2 f '' g ok=13 h k=13 i =13 j 13 k 3 l ''
while [ "$#" != 0 ]; do
    reply 1 "$1" "$2" 1
    reply 1 "$1" "$2" 3
    shift 2
done
expect 0 recover
expect 74 init
reply 1 a ok=12 3
ledger 12 0 12 0 0 0
stream 12
echo '20 restart cases, repeated interruptions, competing writers and invalid records passed.'
