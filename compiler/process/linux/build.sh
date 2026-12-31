#!/bin/sh
# Build the opt-in Linux process compiler from Compiler C and the ELF object writer.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 2 ] || [ ! -f "$1" ] || [ ! -x "$1" ] || [ -z "$2" ]; then
    echo "Usage: $0 STREAM_COMPILER NEW_FILE" >&2
    exit 2
fi
if [ "$(uname -s)-$(uname -m)" != Linux-x86_64 ]; then
    echo "Use a native Linux x86-64 stream compiler." >&2
    exit 1
fi
case $1 in /*) compiler=$1 ;; *) compiler=$PWD/$1 ;; esac
case $2 in /*) output=$2 ;; *) output=$PWD/$2 ;; esac
if [ -e "$output" ] || [ -L "$output" ]; then
    echo "Choose a new output path." >&2
    exit 1
fi
CDPATH='' cd -P "$(dirname "$0")/../../.."
. compiler/macos/tools.sh
work=$(mktemp -d "$(dirname "$output")/apace-process.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
compiler/process/assemble.sh linux > "$work/process.apace"
check_product 66bf2e521caecea0f97fb1331342339a1bbd542d0696a7aaa31499d3609b5f8e process.apace

# A Linux B2 build needs the same verified capacity step as stream C.
digest=$(sha256sum < "$compiler")
if [ "${digest%% *}" = "$b2_hash" ]; then
    . compiler/c/bridge.sh
    build_bridge "$compiler"
    compiler="$work/bridge"
fi
compile "$compiler" "$work/process.apace" "$work/compiler"
check_product 1e5f3beb5f9a811000ab66c8c8aa699da55b57b1a6673567908fec3d76c166bc compiler
chmod 700 "$work/compiler"
ln -T "$work/compiler" "$output"
