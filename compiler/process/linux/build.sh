#!/bin/sh
# Build the opt-in Linux process compiler from frozen B and the ELF object writer.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 2 ] || [ ! -f "$1" ] || [ ! -x "$1" ] || [ -z "$2" ]; then
    echo "Usage: $0 COMPILER_B NEW_FILE" >&2
    exit 2
fi
if [ "$(uname -s)-$(uname -m)" != Linux-x86_64 ]; then
    echo "Use a native Linux x86-64 compiler B." >&2
    exit 1
fi
case $1 in /*) compiler=$1 ;; *) compiler=$PWD/$1 ;; esac
case $2 in /*) output=$2 ;; *) output=$PWD/$2 ;; esac
if [ -e "$output" ] || [ -L "$output" ]; then
    echo "Choose a new output path." >&2
    exit 1
fi
CDPATH='' cd -P "$(dirname "$0")/../../.."
p=compiler/process/linux
tmp=$(mktemp -d "$(dirname "$output")/apace-process.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

# Embed the whole canonical import and both line endings in the compiler.
printf '(apace 0)\n' > "$tmp/prefix"
cat compiler/process/import.apace >> "$tmp/prefix"
prefix=$(apps/author/apace-author bytes 216 < "$tmp/prefix")
sed "s/(let expected (fill u8 216 0)/(let expected $prefix/" "$p/object.apace" > "$tmp/object"
sed -f "$p/assemble.sed" compiler/b.apace > "$tmp/base"
sort "$tmp/base" "$tmp/object" > "$tmp/process.apace"

# Verify the splice before compilation and the complete product before release.
(
    cd "$tmp"
    sha256sum --quiet -c - >&2 <<'CHECK'
af5e6387be71e5a71f51b82e9fd1644d63cbb756f166346f748ca09c6ec69676  process.apace
CHECK
    if ! "$compiler" < process.apace > compiler 2> diagnostic || [ -s diagnostic ]; then
        echo 'Could not compile the Linux process target.' >&2
        od -An -v -tu1 diagnostic >&2
        exit 1
    fi
    sha256sum --quiet -c - >&2 <<'CHECK'
5314de8f216a4a8ae6d360fd1a7b326ab5f3f28c473f74fa04ae9f10b761fda7  compiler
CHECK
)
chmod 700 "$tmp/compiler"
ln -T "$tmp/compiler" "$output"
