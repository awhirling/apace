#!/bin/sh
# Package the native process compiler, authoring reader and platform import.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 2 ] || [ ! -f "$1" ] || [ ! -x "$1" ] || [ -z "$2" ]; then
    echo "Usage: $0 STREAM_COMPILER NEW_DIRECTORY" >&2
    exit 2
fi
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
case $(uname -s)-$(uname -m) in
    Darwin-arm64) target=macos; abi=darwin ;;
    Linux-x86_64) target=linux; abi=linux ;;
    *) echo 'Use Apple silicon or Linux x86-64 with glibc.' >&2; exit 1 ;;
esac
case $2 in /*) out=$2 ;; *) out=$PWD/$2 ;; esac
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-process.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
mkdir "$out"
mkdir "$out/lib"
"$here/$target/build.sh" "$1" "$out/lib/compiler"
APACE_AUTHOR_BUILD="$work" "$here/../../apps/author/build.sh" "$1" >&2
collections="$here/../c/collections"
APACE_AUTHOR_BUILD="$work" "$here/../../apps/author/apace-author" build \
    "$collections/check.apace" "$out/lib/check-collections"
cp "$collections/lower.sh" "$collections/lower.awk" "$collections/records.awk" "$collections/rows.awk" "$collections/runtime.apace" \
    "$here/../../apps/author/forms.awk" "$here/../../apps/author/declarations.awk" "$out/lib/"
cp "$work/author" "$work/specialize" "$work/byte-expand" "$work/byte-compact" "$work/byte-origin" \
    "$work/project" "$here/../../apps/author/apace-author" "$here/../../apps/author/diagnose.awk" \
    "$here/../../apps/author/select.sh" "$here/../../apps/author/select.awk" \
    "$here/../../apps/author/project.sh" "$here/../../apps/author/project.awk" "$out/lib/"
cat "$here/import.apace" "$here/io.apace" "$here/stat.apace" "$here/buffers.apace" > "$out/lib/library.apace"
# Make the same byte-array reader available to programs that consume
# editable Apace source. Keep it separate from the default process library.
cp "$here/import.apace" "$here/../../apps/author/expand.apace" "$out/lib/"
case $target in
    macos) xcrun clang -arch arm64 -mmacosx-version-min=11.0 -c "$here/$abi.S" -o "$out/lib/host.o" ;;
    linux) cc -c "$here/$abi.S" -o "$out/lib/host.o" ;;
esac
cp "$here/apace-process" "$out/"
