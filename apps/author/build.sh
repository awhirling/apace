#!/bin/sh
# Build using a local compiler B. Keep a matching compiler for the check command.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
out=${APACE_AUTHOR_BUILD:-"$here/.build"}
if [ "$#" -ne 1 ] || [ ! -x "$1" ] || [ ! -f "$1" ]; then
    echo "Usage: $0 PATH_TO_COMPILER_B" >&2
    exit 2
fi
case $1 in /*) ;; *) set -- "$PWD/$1" ;; esac
mkdir -p "$out"
tmp=$(mktemp -d "$out/build.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
cp "$1" "$tmp/compiler"
chmod 700 "$tmp/compiler"

# Bootstrap once from the tool's own formatted source. Every record starts
# in column one and continuations have no spaces just inside parentheses.
awk '
    /^\(/ && length(record) { print record; record = "" }
    NF { $1 = $1; record = record (length(record) ? " " : "") $0 }
    END { print record }
' "$here/author.apace" > "$tmp/source"
# Try the supplied compiler in place. Never launch a relocated copy of a
# failed input. macOS can restrict where a system tool may be launched.
if ! "$1" < "$tmp/source" > "$tmp/product" 2> "$tmp/error"; then
    echo "Could not compile the authoring tool. Compiler diagnostic bytes follow." >&2
    od -An -tu1 "$tmp/error" >&2
    exit 1
fi
if ! cmp -s "$1" "$tmp/compiler"; then
    echo 'The compiler changed during bootstrap. Retry with a stable build.' >&2
    exit 1
fi
link_tool() {
    case $(uname -s)-$(uname -m) in
        Darwin-arm64)
            mv "$tmp/product" "$tmp/$1.o"
            xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign "$tmp/$1.o" -o "$tmp/$1"
            codesign --verify --strict "$tmp/$1" ;;
        Linux-x86_64) mv "$tmp/product" "$tmp/$1" ;;
        *) echo "Use native compiler B on Apple silicon or Linux x86-64." >&2; exit 1 ;;
    esac
    chmod 700 "$tmp/$1"
}
link_tool author
# The small reader sees at most 65,524 bytes. Each binding needs at
# least seven distinct input bytes, even for "(call x". Its extra 65,536
# output slots cover five tokens per binding and two seven-token headers
# per definition. A callers report needs six per edge and five per name.
sed -E '
    s/\((array|fill) ([^ ]+) 524288([ )])/(\1 \2 65536\3/g
    s/\((array|fill) ([^ ]+) 720896([ )])/(\1 \2 131072\3/g
' "$tmp/source" > "$tmp/small"
"$tmp/compiler" < "$tmp/small" > "$tmp/product"
link_tool author-small
# The new reader must agree with the whitespace-only bootstrap.
APACE_AUTHOR_BUILD="$tmp" "$here/apace-author" canon "$here/author.apace" > "$tmp/rebuilt"
cmp "$tmp/source" "$tmp/rebuilt"
# The byte transforms and project framer are Apace stream programs.
# A second entry on the expander maps diagnostics to the original input.
for unit in expand compact project; do
    APACE_AUTHOR_BUILD="$tmp" "$here/apace-author" canon "$here/$unit.apace" > "$tmp/$unit.source"
    "$tmp/compiler" < "$tmp/$unit.source" > "$tmp/product"
    if [ "$unit" = project ]; then link_tool project; else link_tool "byte-$unit"; fi
done
sed '
    /(label expand_literals)/s/(export run)/(export)/
    /(label literal_origin)/s/(export)/(export run)/
' "$tmp/expand.source" > "$tmp/origin.source"
"$tmp/compiler" < "$tmp/origin.source" > "$tmp/product"
link_tool byte-origin
# Use C's declaration pass for named drafts and ID-bearing programs.
# The draft reader masks the $ prefix only while finding token boundaries.
c="$here/../../compiler/c"
cat "$here/specialize.apace" "$c/scan.apace" "$c/specialize.apace" "$c/diagnostic.apace" > "$tmp/definitions"
APACE_AUTHOR_BUILD="$tmp" "$here/apace-author" canon "$tmp/definitions" > "$tmp/declarations"
"$tmp/compiler" < "$tmp/declarations" > "$tmp/product"
link_tool specialize
verify="$here/../../verification"
cat "$verify/core.apace" "$verify/check.apace" > "$tmp/check.apace"
"$tmp/compiler" < "$tmp/check.apace" > "$tmp/product"
link_tool check
APACE_AUTHOR_BUILD="$tmp" "$here/apace-author" canon "$verify/scalar/checker.apace" > "$tmp/scalar.apace"
"$tmp/compiler" < "$tmp/scalar.apace" > "$tmp/product"
link_tool scalar
mv "$tmp/specialize" "$tmp/byte-expand" "$tmp/byte-compact" "$tmp/byte-origin" "$tmp/project" "$out/"
mv "$tmp/compiler" "$out/compiler"
mv "$tmp/check" "$out/check"
mv "$tmp/scalar" "$out/scalar"
mv "$tmp/author-small" "$out/author-small"
mv "$tmp/author" "$out/author"
echo "Built $here/apace-author"
