#!/bin/sh
# Build the Linux development compiler from an ordinary, verified B2.
set -eu
umask 077
export LC_ALL=C
unset CDPATH

usage() {
    echo "Usage: $0 assemble [--draft] | native PATH_TO_LINUX_B2" >&2
    exit 2
}

host=$(uname -s)-$(uname -m)
mode=${1:-}
case $mode in
    assemble)
        case $# in 1) ;; 2) test "$2" = --draft || usage ;; *) usage ;; esac ;;
    native)
        test "$#" -eq 2 && test -f "$2" && test -x "$2" || usage
        if test "$host" != Linux-x86_64; then
            echo 'Run native on Linux x86-64.' >&2
            exit 1
        fi
        case $2 in /*) input=$2 ;; *) input=$PWD/$2 ;; esac ;;
    *) usage ;;
esac

TMPDIR=${TMPDIR:-/tmp}
case $TMPDIR in /*) ;; *) TMPDIR=$PWD/$TMPDIR ;; esac
export TMPDIR
cd "$(dirname "$0")/../.."
work=$(mktemp -d "$TMPDIR/apace-linux.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

check_sums() {
    case $host in
        Darwin-arm64) shasum -a 256 --quiet --strict -c "$1" ;;
        Linux-x86_64) sha256sum --quiet --strict -c "$1" ;;
        *) echo 'Use Apple silicon or Linux x86-64.' >&2; exit 1 ;;
    esac
} >&2

check_product() (
    cd "$work"
    printf '%s  %s\n' "$1" "$2" | check_sums -
)

compile() {
    status=0
    "$1" < "$2" > "$3" 2> "$work/diagnostic" || status=$?
    if test "$status" -ne 0 || test ! -s "$3" || test -s "$work/diagnostic"; then
        echo "Compilation failed for $2 with $1 (status $status)" >&2
        od -An -tu1 "$work/diagnostic" >&2
        exit 1
    fi
}

# A draft is source only. Every executable build checks the complete splice.
if test "$mode" = assemble && test "$#" -eq 2; then
    sed -f compiler/linux/assemble.sed compiler/b.apace
    exit 0
fi
check_sums compiler/linux/sha256sums
sed -f compiler/linux/assemble.sed compiler/b.apace > "$work/linux.apace"
check_product dbf4360b502b0759fce714a989130b2bda0939378861e0bb503c4ddac01e3cc9 linux.apace
if test "$mode" = assemble; then
    cat "$work/linux.apace"
    exit 0
fi

{
    echo 'Checking B2 and building the Linux development compiler'
    check_sums compiler/sha256sums
    cat "$input" > "$work/b2"
    check_product bb7180d6dc02129755a7c3c33efa33866e2980cc4febbe9d73f5ed85484bd874 b2
    chmod 700 "$work/b2"
    compile "$work/b2" "$work/linux.apace" "$work/d0"
    check_product dddf00eef0540d3603fb1f146c8460e9cf19a88f281750812ceacae8cd2da27b d0
    chmod 700 "$work/d0"
    compile "$work/d0" "$work/linux.apace" "$work/d1"
    cmp "$work/d0" "$work/d1"
    chmod 700 "$work/d1"
    compile "$work/d1" "$work/linux.apace" "$work/d2"
    cmp "$work/d1" "$work/d2"
    chmod 700 "$work/d2"

    echo 'Comparing B2 and D2 images, runtime behavior and diagnostics'
    mkdir "$work/images"
    for src in docs/fixtures/reverse docs/fixtures/staged bootstrap/fixtures/bump \
        bootstrap/fixtures/rotate compiler/fixtures/reordered compiler/fixtures/words \
        compiler/fixtures/reads compiler/fixtures/borrow compiler/fixtures/faults \
        compiler/fixtures/options compiler/fixtures/table compiler/fixtures/records \
        bootstrap/planner bootstrap/expander compiler/b
    do
        image=$work/images/${src##*/}
        compile "$work/b2" "$src.apace" "$work/reference"
        compile "$work/d2" "$src.apace" "$image"
        cmp "$work/reference" "$image"
        chmod 700 "$image"
    done
    cmp "$work/b2" "$work/images/b"
    compiler/tests/fixtures.sh "$work/images"
    compiler/tests/diagnostics.sh "$work/b2" "$work/d2"
    rm "$work/reference" "$work/diagnostic"
} >&2
printf '%s\n' "$work"
trap - EXIT
