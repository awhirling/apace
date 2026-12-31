#!/bin/sh
# Build C on one host. See readme.md for the two-host reconstruction.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/../macos/tools.sh"

usage() {
    cat >&2 <<'USAGE'
Usage:
  compiler/c/build.sh assemble linux|macos [--draft]
  compiler/c/build.sh native PATH_TO_B
  compiler/c/build.sh develop PATH_TO_C2
  compiler/c/build.sh cross PATH_TO_LINUX_B2
  compiler/c/build.sh bootstrap CROSS_DIRECTORY
USAGE
    exit 2
}

mode=${1:-}
draft=no
case "$mode" in
    assemble)
        case $# in 2) ;; 3) test "$3" = --draft || usage; draft=yes ;; *) usage ;; esac
        case "$2" in linux|macos) target=$2 ;; *) usage ;; esac ;;
    native|cross|bootstrap|develop)
        test "$#" = 2 && test -n "$2" || usage
        case "$2" in /*) input=$2 ;; *) input=$PWD/$2 ;; esac
        case "$host:$mode" in
            Linux-x86_64:native|Linux-x86_64:develop) target=linux ;;
            Linux-x86_64:cross|Darwin-arm64:native|Darwin-arm64:bootstrap|Darwin-arm64:develop) target=macos ;;
            *) fail "Cannot run $mode on $host." ;;
        esac
        if test "$mode" = develop; then draft=yes; fi
        if test "$mode" = bootstrap; then
            test -d "$input" || usage
        else
            test -f "$input" && test -x "$input" || usage
        fi ;;
    *) usage ;;
esac
cd "$(dirname "$0")/../.."
c=compiler/c
work=$(mktemp -d "$TMPDIR/apace-c.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Formatted Apace records start in column one. Keep the bootstrap independent
# of apace-author. Only whitespace and whole-record order change here.
assemble() {
    awk '
        /^\(/ && length(record) { print record; record = "" }
        NF { $1 = $1; record = record (length(record) ? " " : "") $0 }
        END { print record }
    ' "$c"/*.apace "$c/$1"/*.apace > "$work/records"
    if test "$1" = macos; then
        # Reuse the ARM64 library, selecting C's local definitions
        # by stable ID. No edits inside an inherited function.
        cat "$c"/macos/*.apace > "$work/local-mac"
        awk 'NR == FNR { if ($1 == "(fn") local_id[$2] = 1; next }
             !($2 in local_id)' "$work/local-mac" "$mac/memory.apace" "$mac/optimize.apace" "$mac/words.apace" >> "$work/records"
        cat "$mac/arm64.apace" "$mac/layout.apace" "$mac/macho.apace" >> "$work/records"
    fi
    sort -k2,2 "$work/records" > "$work/$1.apace"
    rm "$work/records"
    if test "$draft" = no; then
        case $1 in
            linux) check_product 6308ec9b205e490a5cc35c8bb0b4fe473922318ebfcc1250715b8bfd22693d01 linux.apace ;;
            macos) check_product 8b9a3247474eff6d2c1c06b6f8ad325e215dc625cf999ec4d6c6473ca6aab38e macos.apace ;;
        esac
    fi
}

if test "$draft" = no; then
    check_sums "$c/sha256sums"
    check_inputs
fi
assemble "$target"
source_c=$work/$target.apace
if test "$mode" = assemble; then
    cat "$source_c"
    exit 0
fi

# Compile and reproduce the capacity-only step before using it. Preserve
# both the intermediate source and image in the build directory.
if test "$host" = Linux-x86_64 && test "$mode" != develop; then
    echo 'Rebuilding the larger bootstrap compiler with B2' >&2
    cp "$input" "$work/b2"
    check_product "$b2_hash" b2
    chmod 700 "$work/b2"
    sed -f "$c/bridge.sed" compiler/b.apace > "$work/bridge.apace"
    check_product 8bf2f5affdcc778b73e9fcae15f8fcfdf135d63e69029a11f2f7a031de6d4963 bridge.apace
    compile "$work/b2" "$work/bridge.apace" "$work/bridge"
    check_product f82b4e5c6be1fa602bd939fe288b9eaa862fa210e6b7f134d0d59a58aecab112 bridge
    chmod 700 "$work/bridge"
    compile "$work/bridge" "$work/bridge.apace" "$work/rebuilt"
    cmp "$work/bridge" "$work/rebuilt" >&2
    rm "$work/rebuilt"
    input=$work/b2
fi

case "$host:$mode" in
    Linux-x86_64:develop) compile "$input" "$source_c" "$work/c0" ;;
    Linux-x86_64:native)
        compile "$work/bridge" "$source_c" "$work/c0"
        check_product de2a27e5eaab82e389d30070816cd5a3be98eef13d86dfc0574049e8b29ef7b0 c0 ;;
    Linux-x86_64:cross)
        compile "$work/bridge" "$source_c" "$work/cross"
        check_product 2b21493cbd3f3d94b5cb24abed6f662d95d03ec5f735745a0f8ee3bb52e22235 cross
        chmod 700 "$work/cross"
        "$mac/build.sh" assemble > "$work/reference.apace"
        compile "$input" "$work/reference.apace" "$work/reference"
        check_product 9ad1da1c748ea2b53fefc0f446ba01cd67c28a49d0c5a930e44b150432bdc5f2 reference
        chmod 700 "$work/reference"
        input=$work/reference
        compile "$work/cross" "$source_c" "$work/c0.o"
        compile "$input" "$source_c" "$work/reference.o"
        cmp "$work/reference.o" "$work/c0.o" >&2 ;;
    Darwin-arm64:native|Darwin-arm64:develop)
        compile "$input" "$source_c" "$work/c0.o" ;;
    Darwin-arm64:bootstrap)
        cmp "$input/macos.apace" "$source_c" >&2
        cp "$input/c0.o" "$work/c0.o" ;;
esac
ext=
if test "$target" = macos; then
    if test "$mode" != develop; then
        check_product 2c35bf0ed16d85d295984555a59548d683dea5e6ac9163ab83b599b8a14ede35 c0.o
    fi
    ext=.o
fi

# Compare raw ELF images or pre-link Mach-O objects at each generation.
{
    if test "$mode" = cross; then
        compiler=$work/cross
    else
        echo "Comparing C0, C1 and C2 for $target"
        for stage in 0 1 2; do
            compiler=$work/c$stage
            if test "$stage" -gt 0; then
                compile "$previous" "$source_c" "$compiler$ext"
                # The previous compiler may emit different code after an edit.
                if test "$stage" = 2 || test "$mode" != develop; then
                    cmp "$previous$ext" "$compiler$ext"
                fi
            fi
            if test "$target" = linux; then chmod 700 "$compiler"; else link_mac "$compiler"; fi
            previous=$compiler
        done
    fi
    if test "$mode" = cross; then
        bytes=$("$c/storage.sh" "$compiler" 469762048)
        echo "The cross compiler requires $bytes bytes of writable storage"
    else
        bytes=$("$c/storage.sh" "$compiler$ext" 469762048)
        echo "C2 requires $bytes bytes of writable storage"
    fi
    echo 'Comparing diagnostics and reference programs'
    compiler/tests/diagnostics.sh "$compiler"
    mkdir "$work/images"
    for src in $fixtures; do
        name=${src##*/}$ext
        compile "$compiler" "$src.apace" "$work/images/$name"
        if test "$mode" = develop; then
            continue
        elif test "$mode" = bootstrap; then
            cmp "$input/images/$name" "$work/images/$name"
        else
            compile "$input" "$src.apace" "$work/expected"
            cmp "$work/expected" "$work/images/$name"
        fi
    done
    if test "$target" = linux; then
        if test "$mode" != develop; then cmp "$work/b2" "$work/images/b"; fi
        chmod 700 "$work/images/"*
        compiler/tests/fixtures.sh "$work/images"
    elif test "$mode" = develop; then
        "$mac/tests/run.sh" "$compiler"
    fi
    if test "$mode" != cross; then
        "$c/tests/run.sh" "$compiler" "$source_c"
        compiler/conformance/run.sh "$compiler"
    fi
    rm -f "$work/expected" "$work/diagnostic"
} >&2
printf '%s\n' "$work"
trap - EXIT
