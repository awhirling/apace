#!/bin/sh
# Build the opt-in process compiler with a trusted, ordinary native B.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/../../macos/tools.sh"
if test "$#" -ne 2 || ! test -f "$1" || ! test -x "$1" || test -z "$2"; then
    echo "Usage: $0 COMPILER_B NEW_FILE" >&2
    exit 2
fi
test "$host" = Darwin-arm64 || fail 'Build the process compiler on Apple silicon.'
case "$1" in /*) compiler=$1 ;; *) compiler="$PWD/$1" ;; esac
case "$2" in /*) output=$2 ;; *) output="$PWD/$2" ;; esac
if test -e "$output" || test -L "$output"; then fail "Output exists: $output"; fi
cd "$(dirname "$0")/../../.."
target=compiler/process/macos

# Publish only a complete signed executable. Keep the link on one filesystem.
work=$(mktemp -d "$(dirname "$output")/.apace-process.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
compiler/macos/build.sh assemble > "$work/base.apace"
sed -f "$target/assemble.sed" "$work/base.apace" > "$work/wired.apace"

# Match the complete canonical header and first definition, including both LFs.
printf '(apace 0)\n' > "$work/prefix"
cat compiler/process/import.apace >> "$work/prefix"
prefix=$(apps/author/apace-author bytes 216 < "$work/prefix")
sed "s/(let prefix (fill u8 216 0)/(let prefix $prefix/" "$target/process.apace" > "$work/target.apace"
sort "$work/wired.apace" "$work/target.apace" > "$work/compiler.apace"
check_product da493dba3af8e0aa723f813dfeeb5ffc145c88bc1fc1536a9227ecc2b00765d7 compiler.apace
compile "$compiler" "$work/compiler.apace" "$work/process.o"
check_product 6ce6dcc6d5ce08fe243f1f34dc96cdee585dd375dc1af21b53580d087ad285c8 process.o || {
    echo 'Check the process compiler source and use compiler B from the same Apace revision.' >&2
    echo 'To rebuild from a trusted older compiler, run compiler/macos/build.sh native PATH_TO_COMPILER_B and use mac2 from the result.' >&2
    exit 1
}
link_mac "$work/process"
ln "$work/process" "$output"
