#!/bin/sh
# Run two local revision B models. No installed services or live grants.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/provider
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
work=$(mktemp -d "${TMPDIR:-/tmp}/provider.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

build() {
    apps/author/apace-author canon "$1" > "$work/$2.canon"
    "$bin/compiler" < "$work/$2.canon" > "$work/$2"
    case $(uname -s) in
        Darwin)
            mv "$work/$2" "$work/$2.o"
            xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
                "$work/$2.o" -o "$work/$2" ;;
    esac
    chmod 700 "$work/$2"
}
build "$dir/queue.apace" queue
build docs/fixtures/host/writer.apace writer
test "$(wc -c < "$work/queue.canon")" -eq 3064
test "$(openssl dgst -sha256 -r "$work/queue.canon" | awk '{print $1}')" = \
    f290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7

exchange() {
    printf '%s' "$1" | xxd -r -p > "$work/in"
    rc=0
    "$work/queue" < "$work/in" > "$work/out" || rc=$?
    actual=$(xxd -p "$work/out")
    if test "$rc" -eq 1 && test -z "$actual"; then actual=-
    elif test "$rc" -ne 0; then exit "$rc"
    fi
}
expect() {
    exchange "$1"
    if test "$actual" != "$2"; then
        printf 'Input %s expected %s received %s\n' "$1" "$2" "$actual" >&2
        exit 1
    fi
}

awk -f "$dir/cases.awk" > "$work/cases"
test "$(wc -l < "$work/cases")" -eq 720
while read -r frame answer; do
    expect "$frame" "$answer"
done < "$work/cases"
# Bad head, occupancy, closure, watch, inconsistent watches and bad framing.
for frame in 0300000000000044 0004000000000044 0000020000000044 \
    0000000400000044 0000000200000044 0003000300000044 \
    00000000000000 0000000000000057 000000000000004400 000000000000003f
do
    expect "$frame" -
done
printf 'Queue passed 720 transition cases and 10 malformed inputs.\n'

# Replay the host through the current event. It sees the answer, never the ring.
host() {
    events=$events$1
    printf %s "$events" | "$work/writer" > "$work/host"
    view=$(dd if="$work/host" bs=1 count=6 2>/dev/null)
    confirmed=$(xxd -p -s 6 "$work/host")
}
step() {
    exchange "$q$1"
    test "$actual" != -
    q=$(xxd -p -l 7 "$work/out")
    payload=${actual#"$q"}
}
submit() {
    host S
    case "$view" in
        ?-P0??) line=6f6b3d31320a ;;
        ?-P1??) line=6f6b3d31330a ;;
        *) echo "No submission in $view" >&2; exit 1 ;;
    esac
    held=${view#?????}
    suffix=$(printf '%s\n' "$line" | cut -c "$((13-2*held))"-)
    step "57$suffix"
}
report() {
    case "$1" in
        000[1-6]000000) host "$(printf '%s\n' "$1" | cut -c 4)" ;;
        01) host B ;;
        02) host C ;;
        *) exit 1 ;;
    esac
}
# Observe acceptance independently, without consulting the reported count.
observe() {
    resident=$(printf '%s\n' "$q" | awk '{
        h=substr($0,1,2)+0
        n=substr($0,3,2)+0
        bytes=substr($0,9)
        print substr(bytes bytes, 2*h+1, 2*n)
    }')
    accepted=$drained$resident
}
trace() {
    q=00000000000000
    events=
    drained=
    host ''
    for event do
        case "$event" in
            W) submit; report "$payload" ;;
            D) step 44; drained=$drained$payload ;;
            C) step 43 ;;
            A) step 41 ;;
            N) step 4e; host N ;;
            K) host K ;;
            PHgt) host PHgt; test "$view" = 2-W030 ;;
            *) exit 1 ;;
        esac
        observe
        if test "$accepted" != "$confirmed"; then
            echo "After $events the stream has $accepted and the host credits $confirmed" >&2
            exit 1
        fi
    done
}

# Transfer while parked. Exercise drains on both sides of arming a watch.
trace W K W A K PHgt D N W K W D D D A N K W K \
    W K W A K D D D N W K W A D D D N K W K D D
test "$view" = 2-E200
test "$drained" = 6f6b3d31320a6f6b3d31330a
test -z "$resident"

# Close wakes a blocked writer. Earlier accepted bytes are still drainable.
trace W K W A C N K W K D D D
test "$view" = 1-F030
test "$drained" = 6f6b3d
trace W C K W K
test "$view" = 1-F030
test "$resident" = 6f6b3d

# Hold back the notification while the peer drains and the owner tries to leave.
trace
submit
answer=$payload
step 44
drained=$payload
host '?PH'
observe
test "$drained" = 6f
test "$accepted" = 6f6b3d
test "$view" = 1PP006
test -z "$confirmed"
report "$answer"
test "$view" = 1PA000
test "$accepted" = "$confirmed"
host KH
test "$view" = 2-R030

# Change a stored byte while preserving the entire successful notification.
trace
submit
q=${q%3d}21
report "$payload"
test "$view" = 1-A000
test "$confirmed" = 6f6b3d
test "$payload" = 0003000000
observe
test "$accepted" = 6f6b21
test "$accepted" != "$confirmed"
printf 'The stream survived handover and closure. The byte check caught a false report.\n'
