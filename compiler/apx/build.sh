#!/bin/sh
# Assemble a target from the frozen row reader and instruction templates.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ -z "$1" ]; then
    echo "Usage: $0 NEW_DIRECTORY | --source" >&2
    exit 2
fi
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=$here/../..
a=$root/apps/author/apace-author
bin=${APACE_AUTHOR_BUILD:-"$root/apps/author/.build"}
work=$(mktemp -d "${TMPDIR:-/tmp}/apx-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
sed -f "$here/assemble.sed" "$root/bootstrap/expander.apace" > "$work/assembled"
cat "$here/image.apace" >> "$work/assembled"
"$a" canon "$work/assembled" > "$work/image"
if [ "$1" = --source ]; then cat "$work/image"; exit 0; fi

# A changed splice or reordered bootstrap must be reviewed before building.
if command -v sha256sum >/dev/null; then
    sum=$(sha256sum < "$work/image")
else
    sum=$(shasum -a 256 < "$work/image")
fi
if [ "${sum%% *}" != 3e6e94ada41262c78fdb07099769826f1fc6cdc550806625c78dc7c4cccfdb91 ]; then
    echo 'The assembled expander changed. Review the --source output.' >&2
    exit 1
fi
case $1 in /*) out=$1 ;; *) out=$PWD/$1 ;; esac
mkdir "$out"
mkdir "$out/lib"
"$a" build "$root/bootstrap/planner.apace" "$out/lib/plan"
"$a" build "$work/image" "$out/lib/expand"
"$a" build "$root/bootstrap/expander.apace" "$out/lib/elf"
cp "$here/compare.awk" "$out/lib/"
cp "$a" "$bin/author" "$bin/byte-expand" "$bin/byte-origin" "$out/lib/"
cp "$here/apace-apx" "$out/"
