#!/bin/sh
# Rebuild a pinned development compiler. See readme.md for the trust assumptions.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/tools.sh"

usage() {
    cat >&2 <<'USAGE'
Run from the repository root.
  compiler/macos/build.sh assemble [--draft]
  compiler/macos/build.sh cross PATH_TO_LINUX_B2
  compiler/macos/build.sh bootstrap CROSS_DIRECTORY
  compiler/macos/build.sh native PATH_TO_TRUSTED_MAC_COMPILER
USAGE
    exit 2
}

mode=${1:-}
draft=no
case "$mode" in
    assemble)
        if test "$#" -eq 2 && test "$2" = --draft; then
            draft=yes
        elif test "$#" -ne 1; then usage; fi ;;
    cross|native|bootstrap)
        test "$#" -eq 2 && test -n "$2" || usage
        case "$2" in /*) input=$2 ;; *) input="$PWD/$2" ;; esac
        case "$mode" in
            cross) test "$host" = Linux-x86_64 || fail 'Run cross on Linux x86-64.' ;;
            *) test "$host" = Darwin-arm64 || fail "Run $mode on Apple silicon." ;;
        esac
        if test "$mode" = bootstrap; then
            test -d "$input" || fail "Missing cross directory $input"
        else
            test -f "$input" && test -x "$input" || fail "Expected an executable compiler at $input"
        fi ;;
    *) usage ;;
esac

cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR%/}/apace-mac.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Keep the Linux source unchanged. Check the entire result of the splice.
if test "$draft" = no; then check_inputs; fi
sed -f "$mac/assemble.sed" compiler/b.apace > "$work/base.apace"
sort "$work/base.apace" "$mac/frontend.apace" "$mac/arm64.apace" "$mac/macho.apace" \
    "$mac/optimize.apace" "$mac/layout.apace" "$mac/memory.apace" "$mac/words.apace" > "$work/mac.apace"
rm "$work/base.apace"
if test "$draft" = no; then
    check_product 9101a37a5f52a9a3dedc93a8e5d8de8949e5bd227efe48a4a19808a8d6dca99f mac.apace
fi
if test "$mode" = assemble; then
    cat "$work/mac.apace"
    exit 0
fi

case "$mode" in
    cross)
        echo 'Building the Linux cross compiler with B2' >&2
        cp "$input" "$work/b2"
        check_product "$b2_hash" b2
        chmod 700 "$work/b2"
        compile "$work/b2" "$work/mac.apace" "$work/cross"
        check_product 9ad1da1c748ea2b53fefc0f446ba01cd67c28a49d0c5a930e44b150432bdc5f2 cross
        chmod 700 "$work/cross"
        first="$work/cross" ;;
    native)
        # An older trusted compiler can emit different instructions for this
        # first build. Its self-build must produce the pinned object below.
        echo 'Building with the supplied native compiler' >&2
        compile "$input" "$work/mac.apace" "$work/start.o"
        link_mac "$work/start"
        first="$work/start" ;;
    bootstrap)
        # Never run a transferred executable or link a transferred fixture.
        cmp "$input/mac.apace" "$work/mac.apace" >&2
        cp "$input/mac0.o" "$work/mac0.o" ;;
esac
if test "$mode" != bootstrap; then
    compile "$first" "$work/mac.apace" "$work/mac0.o"
fi
check_product 5c17532ab805b5dec58e155b250895f45399cf30741834d9390f2ed728378776 mac0.o

if test "$mode" = cross; then
    echo 'Checking diagnostics and compiling reference objects' >&2
    compiler/tests/diagnostics.sh "$first" >&2
    for source in $fixtures; do
        compile "$first" "$source.apace" "$work/${source##*/}.cross.o"
    done
    rm "$work/b2" "$work/cross"
else
    echo 'Comparing three native compiler objects' >&2
    link_mac "$work/mac0"
    compile "$work/mac0" "$work/mac.apace" "$work/mac1.o"
    cmp "$work/mac0.o" "$work/mac1.o" >&2
    link_mac "$work/mac1"
    compile "$work/mac1" "$work/mac.apace" "$work/mac2.o"
    cmp "$work/mac1.o" "$work/mac2.o" >&2
    link_mac "$work/mac2"
    echo 'Comparing fixture objects' >&2
    for source in $fixtures; do
        name=${source##*/}
        compile "$work/mac2" "$source.apace" "$work/$name.o"
        if test "$mode" = bootstrap; then
            cmp "$input/$name.cross.o" "$work/$name.o" >&2
        else
            compile "$first" "$source.apace" "$work/reference.o"
            cmp "$work/reference.o" "$work/$name.o" >&2
        fi
    done
    if test "$mode" = native; then rm "$work/start" "$work/start.o" "$work/reference.o"; fi
fi
rm "$work/diagnostic"
printf '%s\n' "$work"
trap - EXIT
