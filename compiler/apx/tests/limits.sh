#!/bin/sh
# Exercise the frozen planner's two largest layouts without running any image.
set -eu
export LC_ALL=C
umask 077
if [ "$#" != 1 ] || [ ! -x "$1/lib/expand" ] || [ ! -x "$1/apace-inspect" ]; then
    echo "Usage: $0 PATH_TO_PRIVATE_DIRECTORY" >&2
    exit 2
fi
bin=$(CDPATH='' cd -P "$1" && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/apx-limits.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
printf '0123456789abcdef' > id

# The synthetic plans are layout inputs to the private expander. They do
# not describe qualified programs. All offsets start at row zero.
request() {
    cat id
    printf 'plan 0 0 0 12 0 0\n'
    case $1 in
        bytes)
            awk -v extra="$2" 'BEGIN {
                for (i=0; i<453424; ++i) print "add8 0 0 0"
                for (i=0; i<8; ++i) print (i<3+extra ? "inc 0" : "jump 0")
            }' ;;
        rows)
            awk -v extra="$2" 'BEGIN {
                for (i=0; i<3355346+extra; ++i) print "jump 3355346"
            }' ;;
    esac
    printf 'guard 0 69\nr\n'
}

boundary() {
    request "$1" 0 > request
    "$bin/lib/expand" < request > image 2> err
    test ! -s err
    test "$(wc -c < image)" -eq "$2"
    "$bin/apace-inspect" < image > result
    grep -Fxq 'run @30313233343536373839616263646566   text+10' result
    grep -Fxq 'workspace 12 bytes   return stack 8 bytes' result
    request "$1" 1 > request
    rc=0
    "$bin/lib/expand" < request > image 2> err || rc=$?
    test "$rc" -eq 1
    test ! -s image
    test ! -s err
}

boundary bytes 16776820
boundary rows 16776819
echo 'APX 0 byte and row limits passed.'
