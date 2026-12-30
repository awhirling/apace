#!/bin/sh
# Assemble the existing Apace workers as libraries in one native process.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 3 ] || [ ! -d "$1" ] || [ ! -x "$2/apace-process" ] || [ -z "$3" ]; then
    echo "Usage: $0 ACCORD_SOURCE PROCESS_TOOLS NEW_DIRECTORY | --source" >&2
    exit 2
fi
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
src=$(CDPATH='' cd -P "$1" && pwd)
tools=$(CDPATH='' cd -P "$2" && pwd)
export APACE_AUTHOR_BUILD="$tools/lib"
a=$tools/lib/apace-author
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-native.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
worker() {
    "$a" canon "$src/$1.apace" > "$work/$1"
    if command -v sha256sum >/dev/null; then
        digest=$(sha256sum < "$work/$1")
    else
        digest=$(shasum -a 256 < "$work/$1")
    fi
    if [ "${digest%% *}" != "$2" ]; then
        echo "Review the changed Accord worker before building: $1.apace" >&2
        exit 1
    fi
}
worker store 7d50a9ba2d0d6f5b5761f9d2a2ce2795c388907dc9bf77fea78a3593fadcc0f6
worker graph 931dacf1b5b6c61a63b2a50d9d37a7d14d560c81368f9248ecaa89637727bb7c
worker compare e751683c66cea54da77c00f2e0cd6e314eb984aa9bcac23a4758b5b384c733b3
worker history f1b3984d9b5b7a97da275cba70b5ce058ab53f7fdc64e5f1bc10b8972a593a36
{
    cat "$tools/lib/library.apace"
    "$here/store.sh" "$work/store"
    sed '1d;s/(export run)/(export)/' "$work/graph"
    sed '1d;s/(export run)/(export)/' "$work/history"
    # Each index has a 512 KiB half. Row grammar and merge rules stay intact.
    sed '1d;s/(export run)/(export)/;s/16777216/1048576/g' "$work/compare"
    for part in objects common paths construct recover diff diff-report events catalog history cli; do
        cat "$here/$part.apace"
    done
} > "$work/parts"
if [ "$3" = --source ]; then
    # Reproducible library view. An unconfigured executable always replays.
    cat "$here/cache.apace" >> "$work/parts"
else
    case $3 in /*) out=$3 ;; *) out=$PWD/$3 ;; esac
    mkdir "$out"
    out=$(CDPATH='' cd -P "$out" && pwd)
    cache=$(mktemp -d "$out/verified.XXXXXXXX")
    if [ "${#cache}" -le 252 ]; then
        expr=$(printf '%s' "$cache" | "$a" bytes 8192)
        sed "/(label ac_cache_root)/s/(body (fill u8 8192 0))/(body $expr)/" \
            "$here/cache.apace" >> "$work/parts"
    else
        echo 'Installation path too long for a cache binding. Using full replay.' >&2
        cat "$here/cache.apace" >> "$work/parts"
    fi
fi
{
    printf '(apace 0)\n'
    sort -k2,2 "$work/parts"
} > "$work/accord.apace"
if [ "$3" = --source ]; then
    cat "$work/accord.apace"
else
    "$tools/apace-process" --canonical "$work/accord.apace" "$out/accord"
fi
