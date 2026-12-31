#!/bin/sh
# Assemble the process profile of the verified C source for either host.
set -eu
umask 077
export LC_ALL=C
case ${1:-} in
    macos) writer=process.apace; binding=prefix ;;
    linux) writer=object.apace; binding=expected ;;
    *) echo "Usage: $0 linux|macos" >&2; exit 2 ;;
esac
CDPATH='' cd -P "$(dirname "$0")/../.."
p=compiler/process
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-assemble.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
compiler/c/build.sh assemble "$1" > "$work/base"
sed -f "$p/$1/assemble.sed" -f "$p/frames.sed" "$work/base" > "$work/wired"

# Match the full canonical header and first definition, including both LFs.
printf '(apace 0)\n' > "$work/prefix"
cat "$p/import.apace" >> "$work/prefix"
prefix=$(apps/author/apace-author bytes 216 < "$work/prefix")
sed "s/(let $binding (fill u8 216 0)/(let $binding $prefix/" "$p/$1/$writer" > "$work/writer"
sort -k2,2 "$p/frames.apace" "$work/wired" "$work/writer"
