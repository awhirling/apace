#!/bin/sh
# Build the opt-in process compiler from the shared Compiler C passes.
set -eu
umask 077
export LC_ALL=C
. "$(dirname "$0")/../../macos/tools.sh"
if test "$#" -ne 2 || ! test -f "$1" || ! test -x "$1" || test -z "$2"; then
    echo "Usage: $0 STREAM_COMPILER NEW_FILE" >&2
    exit 2
fi
test "$host" = Darwin-arm64 || fail 'Build the process compiler on Apple silicon.'
case "$1" in /*) compiler=$1 ;; *) compiler="$PWD/$1" ;; esac
case "$2" in /*) output=$2 ;; *) output="$PWD/$2" ;; esac
if test -e "$output" || test -L "$output"; then fail "Output exists: $output"; fi
cd "$(dirname "$0")/../../.."

# Publish only a complete signed executable. Keep the link on one filesystem.
work=$(mktemp -d "$(dirname "$output")/.apace-process.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
compiler/process/assemble.sh macos > "$work/compiler.apace"
check_product f65f0e9266c185ec4ac88bde50ad00f1de0dad87e9c53aa871edbeb5598b19a8 compiler.apace
compile "$compiler" "$work/compiler.apace" "$work/process.o"
check_product ae6c045bd663b0cef980ffac0da57b37c50cc8de01b5266818c6427336fa50c7 process.o
link_mac "$work/process"
ln "$work/process" "$output"
