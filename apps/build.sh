#!/bin/sh
# Collect the command-line tools in one private, movable directory.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 2 ] || [ ! -f "$1" ] || [ ! -x "$1" ] || [ -z "$2" ]; then
    echo "Usage: $0 PATH_TO_COMPILER_B NEW_DIRECTORY" >&2
    exit 2
fi
root=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
case $2 in /*) out=$2 ;; *) out=$PWD/$2 ;; esac
mkdir "$out"
trap 'rm -rf "$out"' EXIT
trap 'exit 1' HUP INT TERM
lib=$out/lib
author=$lib/apps/author
verify=$lib/verification
mkdir -p "$out/bin" "$author" "$verify/scalar" "$verify/adoption" "$verify/accord"
mkdir "$lib/apps/package"
cp "$root"/apps/package/package.sh "$root"/apps/package/package.awk "$lib/apps/package/"
cp -R "$root/stdlib" "$lib/"
cp "$root/license.md" "$out/"
cp "$root/apps/author/apace-author" "$root/apps/author/diff.awk" "$root/apps/author/forms.awk" \
    "$root/apps/author/declarations.awk" "$root/apps/author/diagnose.awk" \
    "$root/apps/author/select.sh" "$root/apps/author/select.awk" \
    "$root/apps/author/project.sh" "$root/apps/author/project.awk" "$author/"
cp "$root/verification/scalar/probe.apace" "$verify/scalar/"
cp "$root/verification/accord/snapshots.sh" "$verify/accord/"
cp "$root"/verification/scalar/*.sh "$root"/verification/scalar/*.awk "$verify/scalar/"
cp "$root"/verification/adoption/adopt.sh "$root"/verification/adoption/parts.awk "$verify/adoption/"
export APACE_AUTHOR_BUILD="$author/.build"
"$root/apps/author/build.sh" "$1" > /dev/null
compiler=$APACE_AUTHOR_BUILD/compiler
"$root/compiler/apx/build.sh" "$lib/apx"
if ! "$root/compiler/process/build.sh" "$compiler" "$lib/process" 2> "$out/process.log"; then
    cat "$out/process.log" >&2
    exit 1
fi
rm "$out/process.log"
# Pair the ordinary compiler with the process build for projects that
# also test their stream programs in isolation.
cp "$compiler" "$lib/process/b"
"$root/apps/inspect/build.sh" --process "$lib/process" "$out/bin/apace-inspect"
for command in apace-author apace-process apace-apx; do
    cp "$root/apps/launch.sh" "$out/bin/$command"
done
trap - EXIT
printf '%s\n' "$out"
