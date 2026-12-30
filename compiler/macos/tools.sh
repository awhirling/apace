# Shared by build.sh and tests/run.sh. Resolve caller paths before changing directory.
unset CDPATH
TMPDIR=${TMPDIR:-/tmp}
case "$TMPDIR" in /*) ;; *) TMPDIR="$PWD/$TMPDIR" ;; esac
export TMPDIR

mac=compiler/macos
fixtures='docs/fixtures/reverse docs/fixtures/staged bootstrap/fixtures/bump
    bootstrap/fixtures/rotate compiler/fixtures/reordered compiler/fixtures/words
    compiler/fixtures/reads compiler/fixtures/borrow compiler/fixtures/faults
    compiler/fixtures/options compiler/fixtures/table compiler/fixtures/records
    bootstrap/planner bootstrap/expander compiler/b apps/inspect/inspect'
b2_hash=bb7180d6dc02129755a7c3c33efa33866e2980cc4febbe9d73f5ed85484bd874

fail() {
    echo "$*" >&2
    exit 1
}

host=$(uname -s)-$(uname -m)
check_sums() {
    case "$host" in
        Darwin-arm64) shasum -a 256 --quiet --strict -c "$1" ;;
        Linux-x86_64) sha256sum --quiet --strict -c "$1" ;;
        *) fail 'Use Apple silicon or Linux x86-64.' ;;
    esac
} >&2

# Only known product names go into checksum records, never a directory path.
check_product() (
    cd "$work"
    printf '%s  %s\n' "$1" "$2" | check_sums -
)

check_inputs() {
    check_sums compiler/macos/sha256sums
    check_sums compiler/sha256sums
    check_sums bootstrap/seed/0/sha256sums
}

compile() {
    status=0
    "$1" < "$2" > "$3" 2> "$work/diagnostic" || status=$?
    if test "$status" -ne 0 || test ! -s "$3" || test -s "$work/diagnostic"; then
        echo "Compilation failed for $2 with $1 (status $status)" >&2
        od -An -tu1 "$work/diagnostic" >&2
        exit 1
    fi
}

link_mac() {
    xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$1.o" -o "$1"
    codesign --verify --strict "$1"
    test "$(lipo -archs "$1")" = arm64 || fail "Expected arm64 for $1"
}
