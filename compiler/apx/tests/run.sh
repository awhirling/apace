#!/bin/sh
# Treat every output as data. Only the compiler and inspector are invoked.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 1 ] || [ ! -x "$1/apace-apx" ] || [ ! -x "$1/apace-inspect" ]; then
    echo "Usage: $0 PATH_TO_PRIVATE_DIRECTORY" >&2
    exit 2
fi
bin=$(CDPATH='' cd -P "$1" && pwd)
suite=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
root=$(CDPATH='' cd -P "$suite/../../.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-apx-test.XXXXXXXX")
work=$(CDPATH='' cd -P "$work" && pwd)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"

fail() { echo "$*" >&2; exit 1; }
compile() {
    if ! "$bin/apace-apx" "$1" "$2" > out 2> err; then
        cat err >&2
        fail "Compilation failed for $1"
    fi
    [ ! -s out ] && [ ! -s err ] || fail "Unexpected terminal output for $1"
    [ -s "$2" ] && [ ! -x "$2" ] || fail "Expected a data file at $2"
}
bytes() {
    if [ "$1" = 1 ]; then echo '1 byte'; else echo "$1 bytes"; fi
}
# Image name, source, run ID, text offset, input, output, workspace, stack.
check() {
    compile "$2" "$1.apx"
    "$bin/apace-inspect" < "$1.apx" > actual
    cat > expected <<EOF
APX 0   x86-64   exchange/0
run @$3   text+$4
input up to $(bytes "$5")   output up to $(bytes "$6")
workspace $7 bytes   return stack $8 bytes
declared effects none
EOF
    diff -u expected actual || fail "Wrong declaration for $1"
    "$bin/apace-apx" --check "$2" "$1.apx" > result
    grep -q '^APX 0 matches the source' result || fail "Could not reproduce $1"
}
rejected=0
reject() {
    if "$bin/apace-apx" "$@" > out 2> err; then fail "Unexpected success for $*"; fi
    [ ! -s out ] || fail "Unexpected stdout for $*"
    rejected=$((rejected+1))
}
bad_source() {
    reject "$1" bad.apx
    [ ! -e bad.apx ] && [ ! -L bad.apx ] || fail "Image published for $1"
}

docs=$root/docs/fixtures
boot=$root/bootstrap/fixtures
check reverse "$docs/reverse.apace" be55317a27744f08a522b08f10bb2f76 485 2 2 60 16
xxd -r -p "$docs/reverse.apx.hex" > reference
cmp reference reverse.apx

# Changes at these offsets leave the file parseable. Reproduction needs
# both the header and the instructions to match the selected source.
different() {
    cp reference altered
    printf '%s' "$2" | xxd -r -p > edit
    dd if=edit of=altered bs=1 seek="$1" conv=notrunc 2>/dev/null
    "$bin/apace-inspect" < altered > summary
    cp altered before
    reject --check "$docs/reverse.apace" altered
    grep -Fq "byte $1 ($3)" err || fail "Wrong location for byte $1"
    cmp before altered
}
different 20 e6 entry
different 24 2c workspace
different 28 08 stack
different 36 03 input
different 48 00 ID
different 104 02 instructions
different 689 00 instructions
head -c 1344 reference > altered
reject --check "$docs/reverse.apace" altered
grep -Fq '1345 bytes' err
cat reference edit > altered
reject --check "$docs/reverse.apace" altered
reject --check "$boot/bump.apace" reference
check staged "$docs/staged.apace" bb82787140804710bade6e9d7d4787cd 10 2 2 52 8
check bump "$boot/bump.apace" bab5d9f6563149aea3c528a250a64ec0 10 1 1 40 8
check rotate "$boot/rotate.apace" 492b0a39179a4b7d85bc770ae4c034ac 10 3 3 80 8

# The longest live path is example -> select -> encode -> triple. The other
# branch and the later length call are shorter. Neither an unused binding to
# unused nor the private five-deep path starting at after contributes.
check mixed "$suite/mixed.apace" 5ab1c1e7be3d4a64a4821d203371b30c 855 1 3 132 32
# The same application as readable source and as expanded source.
sed 's/(fill u8 3 (call select (at data 0)))/(bytes 3 "Hi")/' "$suite/mixed.apace" > readable
sed 's/(bytes 3 "Hi")/(put (put (fill u8 3 0) 0 72) 1 105)/' readable > expanded
compile readable quoted.apx
compile expanded expanded.apx
cmp quoted.apx expanded.apx
"$bin/apace-apx" --check readable expanded.apx > result
awk -v depth=1024 -f "$suite/chain.awk" > chain.apace
check chain chain.apace 00000000000000000000000000000400 67521 0 0 8204 8192

# Targets derived from the original revision 0 ELF expander as in
# docs/apx-examples.md. Keep ELF [321,F-149) after the ten trap bytes.
# The adapter's call target minus 311 gives E. Redirect conditional branches
# from ELF offsets 271+10*i to text offsets 2*i for the five fault sites.
if command -v sha256sum >/dev/null 2>&1; then
    sha256sum -c "$suite/sha256sums"
else
    shasum -a 256 -c "$suite/sha256sums"
fi

# A rejected source must leave no partial image, even on a late error.
printf '(apace 0)\n(fn' > torn.apace
sed 's/(export run)/(export)/' "$docs/reverse.apace" > no-entry.apace
sed 's/(export)/(export run)/' "$docs/reverse.apace" > two-entries.apace
sed 's/(call unused x)/(call unused true)/' "$suite/mixed.apace" > late-type.apace
awk -v depth=1025 -f "$suite/chain.awk" > too-deep.apace
for src in missing torn no-entry two-entries late-type too-deep; do bad_source "$src.apace"; done
# Compiler B accepts forward references and bit operations. Revision 0 does not.
bad_source "$root/compiler/fixtures/reordered.apace"
bad_source "$root/compiler/fixtures/faults.apace"

cp "$docs/reverse.apace" 'source file'
compile 'source file' 'first image'
cmp reference 'first image'
"$bin/apace-apx" --check 'source file' 'first image' > result
reject 'source file'
reject 'source file' 'source file'
cmp "$docs/reverse.apace" 'source file'
reject "$boot/bump.apace" 'first image'
cmp reference 'first image'
ln -s 'first image' linked
reject "$boot/bump.apace" linked
[ -L linked ] && cmp reference 'first image' || fail 'Followed or replaced an existing link'
ln -s missing-target dangling
reject 'source file' dangling
[ -L dangling ] && [ ! -e missing-target ] || fail 'Followed or replaced a dangling link'
mkdir directory
reject 'source file' directory
rmdir directory
reject 'source file' directory/missing.apx
printf 'APX 0 compiler passed six image comparisons and %s rejection cases.\n' "$rejected"
