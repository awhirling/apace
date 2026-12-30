#!/bin/sh
# Compile the Apace reader only. Every image, including edited text, stays data.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/service
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
work=$(mktemp -d "${TMPDIR:-/tmp}/service-image.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

apps/author/apace-author canon "$dir/reader.apace" > "$work/program"
"$bin/compiler" < "$work/program" > "$work/reader"
case $(uname -s) in
    Darwin)
        mv "$work/reader" "$work/reader.o"
        xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
            "$work/reader.o" -o "$work/reader" ;;
esac
chmod 700 "$work/reader"
xxd -r -p "$dir/writer.apx.hex" > "$work/original"
xxd -r -p docs/fixtures/reverse.apx.hex > "$work/exchange"
cd "$work"
digest=a0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34
if command -v sha256sum >/dev/null 2>&1; then
    printf '%s  original\n' "$digest" | sha256sum -c -
else
    printf '%s  original\n' "$digest" | shasum -a 256 -c -
fi

expect() {
    ./reader < "$1" > actual
    printf '%s' "$2" > expected
    if ! cmp -s expected actual; then
        printf 'Unexpected verdict for %s, expected %s, got %s\n' "$3" "$2" "$(cat actual)" >&2
        exit 1
    fi
}

edit() {
    cp original changed
    printf '%s' "$2" | xxd -r -p | dd of=changed bs=1 seek="$1" conv=notrunc 2>/dev/null
    expect changed "$3" "offset $1 with $2"
}

expect original V writer
expect exchange U exchange
for n in 0 7 39 48 56 84 112 140 149 330; do
    dd if=original of=short bs=1 count="$n" 2>/dev/null
    expect short X "prefix of $n bytes"
done
cat original original > extra
expect extra X trailing

# Unsupported selectors and malformed lengths, including full-width counts.
edit 0 00 X
edit 4 02 U
edit 8 02 U
edit 12 01 U
edit 16 ffffffff X
edit 20 00000000 X
edit 20 ffffffff X
edit 20 07 D
edit 24 00 X
edit 28 ffffffff X
edit 32 02 U
edit 36 00000080 U

# Position, ceiling and protocol. Widening the slot does not change the site.
edit 40 02 U
edit 44 00 X
edit 44 05 X
edit 44 08 W
edit 44 06010000 W
edit 48 01 X
edit 48 ffffffff X
edit 52 00 X
edit 52 07 X

# Entry order, workspace, stack and fault preamble.
edit 72 0b X
edit 76 1c X
edit 80 00 X
edit 100 0a X
edit 104 10 X
edit 108 0c X
edit 128 bf X
edit 132 15 X
edit 136 0820 X
edit 149 00 X

# A changed ID, a start inside an instruction and a damaged body all pass shape.
edit 56 00 V
edit 100 35 V
edit 150 00 V

# Insert a second slot before the site, then aim the site past both slots.
{ dd if=original bs=1 count=48 2>/dev/null
  dd if=original bs=1 skip=40 count=8 2>/dev/null
  dd if=original bs=1 skip=48 2>/dev/null
} > two
printf '\002' | dd of=two bs=1 seek=24 conv=notrunc 2>/dev/null
printf '\001' | dd of=two bs=1 seek=56 conv=notrunc 2>/dev/null
expect two D second_slot
printf '\002' | dd of=two bs=1 seek=56 conv=notrunc 2>/dev/null
expect two X missing_slot

# A second site needs its own resume range, even for the same definition.
# Split the final return off as a dummy range for this layout test only.
{ dd if=original bs=1 count=56 2>/dev/null
  dd if=original bs=1 skip=48 count=92 2>/dev/null
  dd if=original bs=1 skip=112 2>/dev/null
} > sites
printf '\002' | dd of=sites bs=1 seek=28 conv=notrunc 2>/dev/null
expect sites X duplicate_resume_offset
printf '\276' | dd of=sites bs=1 seek=164 conv=notrunc 2>/dev/null
expect sites V distinct_resume_offsets
printf '\007' | dd of=sites bs=1 seek=60 conv=notrunc 2>/dev/null
expect sites X second_site_too_wide

printf 'Service image layout and six-byte declaration checks passed.\n'
