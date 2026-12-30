#!/bin/sh
# Run the inspector as a CLI, then exercise its functions directly in Apace.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-inspect.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
author=apps/author/apace-author
app=apps/inspect
"$app/build.sh" "$work/inspect"

xxd -r -p < docs/fixtures/reverse.hex > "$work/reverse"
inspect() {
    rc=0
    "$work/inspect" < "$1" > "$work/out" 2> "$work/err" || rc=$?
    if [ "$rc" -ne "$2" ]; then
        printf '%s returned %s, expected %s\n' "$1" "$rc" "$2" >&2
        cat "$work/err" >&2
        exit 1
    fi
    cmp "$3" "$work/out"
    cmp "$4" "$work/err"
}

: > "$work/empty"
printf 'Invalid or unsupported ELF64 input\n' > "$work/rejected"
inspect "$work/reverse" 0 "$app/tests/reverse.txt" "$work/empty"
inspect bootstrap/seed/0/expander.elf 0 "$app/tests/expander.txt" "$work/empty"
head -c 1740 "$work/reverse" > "$work/short"
inspect "$work/short" 1 "$work/empty" "$work/rejected"
cp "$work/reverse" "$work/full"
truncate -s 16777216 "$work/full"
inspect "$work/full" 0 "$app/tests/reverse.txt" "$work/empty"
printf x >> "$work/full"
inspect "$work/full" 64 "$work/empty" "$work/empty"

# Verify dispatch and both kinds of rejection in the combined command.
for image in reverse service/writer; do
    xxd -r -p "docs/fixtures/$image.apx.hex" > "$work/image"
    inspect "$work/image" 0 "$app/tests/apx/${image##*/}.txt" "$work/empty"
done
printf 'APX' > "$work/short"
printf 'Invalid APX image\n' > "$work/rejected"
inspect "$work/short" 1 "$work/empty" "$work/rejected"
printf 'APX\000\002\000\000\000' > "$work/short"
printf 'Unsupported APX image\n' > "$work/rejected"
inspect "$work/short" 1 "$work/empty" "$work/rejected"

# Test the standalone APX reader even for prefixes too short to identify.
"$author" build "$app/apx.apace" "$work/apx"
"$app/tests/apx/run.sh" "$work/apx"
"$app/tests/macho/run.sh" "$work/inspect"
if [ "$(uname -s)-$(uname -m)" = Darwin-arm64 ]; then
    bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
    "$bin/compiler" < compiler/fixtures/words.apace > "$work/words.o"
    "$app/tests/macho/native.sh" "$work/inspect" "$work/words.o" "$work/inspect" "$bin/compiler"
fi

# Give the Apace test its own entry point. The author sorts the combined stream.
sed 's/(export run)/(export)/' "$app/inspect.apace" > "$work/test.apace"
cat "$app/tests/reverse.apace" >> "$work/test.apace"
"$author" build "$work/test.apace" "$work/test"
"$work/test" < "$work/reverse" > "$work/out" 2> "$work/err"
test ! -s "$work/out"
test ! -s "$work/err"
echo 'Inspector tests passed.'
