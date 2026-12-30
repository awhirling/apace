#!/bin/sh
# Rebuild the development seed and compiler B in an isolated Linux environment.
# Read bootstrap/seed/0/readme.md and check the trusted inputs first.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 0 ]; then
    echo "Usage: $0" >&2
    exit 2
fi
if [ "$(uname -s)-$(uname -m)" != Linux-x86_64 ]; then
    echo 'Rebuild compiler B in an isolated Linux x86-64 environment.' >&2
    exit 1
fi

TMPDIR=${TMPDIR:-/tmp}
case $TMPDIR in /*) ;; *) TMPDIR=$PWD/$TMPDIR ;; esac
export TMPDIR
CDPATH='' cd -P "$(dirname "$0")/.."
seed=$PWD/bootstrap/seed/0
work=$(mktemp -d "$TMPDIR/apace.XXXXXXXX")
first=$work/first
rebuilt=$work/rebuilt
b=$work/compiler
trap 'if [ "$?" -ne 0 ]; then echo "Rebuild failed. Retained files in $work" >&2; fi' EXIT
trap 'exit 1' HUP INT TERM

check_digest() {
    sum=$(sha256sum < "$1")
    if [ "${sum%% *}" != "$2" ]; then
        echo "Wrong digest for $1. Expected $2, got ${sum%% *}." >&2
        exit 1
    fi
}

check_manifest() {
    if ! sha256sum -c "$1" >> "$work/checksums"; then
        cat "$work/checksums" >&2
        exit 1
    fi
}

# Run one stage at a time. A failed producer must never supply the next stage.
generate() {
    if [ ! -x "$1" ]; then
        echo "Cannot execute $1. Use a TMPDIR that allows execution." >&2
        exit 1
    fi
    status=0
    "$1" < "$2" > "$3" 2> "$work/error" || status=$?
    if [ "$status" -ne 0 ] || [ ! -s "$3" ] || [ -s "$work/error" ]; then
        echo "$1 failed on $2 (status $status)" >&2
        od -An -v -tx1 "$work/error" >&2
        exit 1
    fi
}

reject() {
    status=0
    "$1" < "$2" > "$work/rejected" 2> "$work/error" || status=$?
    if [ "$status" -ne 1 ] || [ -s "$work/rejected" ] || ! cmp "$3" "$work/error"; then
        echo "Expected $1 to reject $2 with status 1 and no output image." >&2
        exit 1
    fi
}

# Compare every byte with the saved hex fixture, including repeated lines.
check_image() {
    od -An -v -tx1 "$1" > "$work/hex"
    tr -d '[:space:]' < "$work/hex" > "$work/actual"
    tr -d '[:space:]' < "$2" > "$work/expected"
    cmp "$work/expected" "$work/actual"
}

rebuild_seed() {
    echo 'Recovering the planner and expander'
    cp "$seed/expander.elf" "$first/expander.elf"
    cmp "$seed/expander.elf" "$first/expander.elf"
    x=$first/expander.elf
    p=$first/planner.elf
    chmod 700 "$x"

    generate "$x" docs/fixtures/reverse.plan "$first/reverse"
    check_image "$first/reverse" docs/fixtures/reverse.hex
    sed '72s/.*/ifnz 44 73/' docs/fixtures/reverse.plan > "$work/bad.plan"
    reject "$x" "$work/bad.plan" /dev/null

    generate "$x" "$seed/planner.plan" "$p"
    head -n 1 "$seed/products.sha256" > "$work/planner.sha256"
    (cd "$first" && check_manifest "$work/planner.sha256")
    chmod 700 "$p"
    generate "$p" docs/fixtures/reverse.apace "$first/reverse.plan"
    cmp docs/fixtures/reverse.plan "$first/reverse.plan"
    sed 's/(use flip @1/(use flip @0/' docs/fixtures/reverse.apace > "$work/bad.apace"
    printf '\002\352\002\000\000\000\000\000\000' > "$work/expected-error"
    reject "$p" "$work/bad.apace" "$work/expected-error"

    generate "$p" bootstrap/planner.apace "$first/planner.plan"
    cmp "$seed/planner.plan" "$first/planner.plan"
    generate "$p" bootstrap/expander.apace "$first/expander.plan"
    (cd "$first" && check_manifest "$seed/products.sha256")
    generate "$x" "$first/planner.plan" "$rebuilt/planner.elf"
    generate "$x" "$first/expander.plan" "$rebuilt/expander.elf"
    cmp "$p" "$rebuilt/planner.elf"
    cmp "$x" "$rebuilt/expander.elf"
    p=$rebuilt/planner.elf
    x=$rebuilt/expander.elf
    chmod 700 "$p" "$x"

    echo 'Repeating the seed checks with the rebuilt pair'
    generate "$p" docs/fixtures/reverse.apace "$rebuilt/reverse.plan"
    cmp docs/fixtures/reverse.plan "$rebuilt/reverse.plan"
    generate "$x" "$rebuilt/reverse.plan" "$rebuilt/reverse"
    cmp "$first/reverse" "$rebuilt/reverse"
    reject "$p" "$work/bad.apace" "$work/expected-error"
    reject "$x" "$work/bad.plan" /dev/null

    generate "$p" bootstrap/expander.apace "$rebuilt/expander.plan"
    generate "$p" bootstrap/planner.apace "$rebuilt/planner.plan"
    cmp "$first/expander.plan" "$rebuilt/expander.plan"
    cmp "$first/planner.plan" "$rebuilt/planner.plan"
    generate "$x" "$rebuilt/expander.plan" "$work/again-x"
    generate "$x" "$rebuilt/planner.plan" "$work/again-p"
    cmp "$x" "$work/again-x"
    cmp "$p" "$work/again-p"

    generate "$p" docs/fixtures/staged.apace "$rebuilt/staged.plan"
    cmp docs/fixtures/staged.plan "$rebuilt/staged.plan"
    generate "$x" "$rebuilt/staged.plan" "$rebuilt/staged"
    check_image "$rebuilt/staged" bootstrap/fixtures/staged.hex
    chmod 700 "$rebuilt/reverse" "$rebuilt/staged"
    printf ab > "$work/input"
    printf ba > "$work/expected"
    generate "$rebuilt/reverse" "$work/input" "$work/output"
    cmp "$work/expected" "$work/output"
    printf '\001\042' > "$work/input"
    printf '\042\001' > "$work/expected"
    generate "$rebuilt/staged" "$work/input" "$work/output"
    cmp "$work/expected" "$work/output"
    printf '\000\042' > "$work/input"
    generate "$rebuilt/staged" "$work/input" "$work/output"
    cmp "$work/input" "$work/output"
}

rebuild_compiler() {
    echo 'Building compiler B and checking the self-builds'
    generate "$p" compiler/b.apace "$b/b.plan"
    check_digest "$b/b.plan" 6f37cbee8b7005ccca76e64d0b0f01430e81fc4e90170aa3eee22661ec7369f5
    generate "$x" "$b/b.plan" "$b/b0"
    check_digest "$b/b0" d412db4eced0b8afbf3a83659e1da774354c925132794e1a1ad35f6e78cd111c
    chmod 700 "$b/b0"
    generate "$b/b0" compiler/fixtures/reordered.apace "$b/forward0"
    check_digest "$b/forward0" 990ca190cd039426675e7659fe0c720d23ad189919f73958313483f5dc37f11b
    generate "$b/b0" compiler/b.apace "$b/b1"
    check_digest "$b/b1" bb7180d6dc02129755a7c3c33efa33866e2980cc4febbe9d73f5ed85484bd874
    chmod 700 "$b/b1"
    generate "$b/b1" compiler/fixtures/reordered.apace "$b/forward1"
    cmp "$b/forward0" "$b/forward1"
    generate "$b/b1" compiler/b.apace "$b/b2"
    cmp "$b/b1" "$b/b2"
    chmod 700 "$b/b2"
    generate "$b/b2" compiler/fixtures/reordered.apace "$b/reordered"
    cmp "$b/forward1" "$b/reordered"
    chmod 700 "$b/reordered"
    generate "$b/b2" compiler/b.apace "$b/again"
    cmp "$b/b2" "$b/again"
}

test_compiler() {
    echo 'Comparing images, diagnostics and runtime behavior'
    for src in docs/fixtures/reverse docs/fixtures/staged bootstrap/fixtures/bump \
        bootstrap/fixtures/rotate compiler/fixtures/words compiler/fixtures/reads \
        compiler/fixtures/borrow compiler/fixtures/faults compiler/fixtures/options \
        compiler/fixtures/table compiler/fixtures/records bootstrap/planner bootstrap/expander
    do
        image=$b/${src##*/}
        generate "$b/b0" "$src.apace" "$b/from0"
        generate "$b/b1" "$src.apace" "$b/from1"
        generate "$b/b2" "$src.apace" "$image"
        cmp "$b/from0" "$image"
        cmp "$b/from1" "$image"
        chmod 700 "$image"
    done
    compiler/tests/diagnostics.sh "$b/b0" "$b/b1" "$b/b2"
    compiler/tests/fixtures.sh "$b"

    echo 'Reproducing both original plans and executables with B2-built tools'
    generate "$b/planner" bootstrap/planner.apace "$b/planner.plan"
    generate "$b/planner" bootstrap/expander.apace "$b/expander.plan"
    cmp "$rebuilt/planner.plan" "$b/planner.plan"
    cmp "$rebuilt/expander.plan" "$b/expander.plan"
    generate "$b/expander" "$b/planner.plan" "$b/planner.elf"
    generate "$b/expander" "$b/expander.plan" "$b/expander.elf"
    cmp "$p" "$b/planner.elf"
    cmp "$x" "$b/expander.elf"
}

# Only return a path on stdout after every comparison succeeds.
{
    echo 'Checking the compiler and seed inputs'
    check_digest compiler/sha256sums 3fbbe26a3a4dabdf8a5855afc733af9b4ae6d11669d2fa262cb041af9c69b02d
    check_manifest compiler/sha256sums
    check_manifest "$seed/sha256sums"
    mkdir "$first" "$rebuilt" "$b"
    rebuild_seed
    rebuild_compiler
    test_compiler
    echo "Verified development compiler at $b/b2"
} >&2
printf '%s\n' "$work"
