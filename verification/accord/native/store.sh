#!/bin/sh
# Include Accord's complete object worker and a smaller specialization.
# The input is apace-author canon STORE.apace, including the (apace 0) line.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
    echo "Usage: $0 CANONICAL_STORE" >&2
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/accord-store.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

check() {
    if command -v sha256sum >/dev/null; then
        digest=$(sha256sum < "$1")
    else
        digest=$(shasum -a 256 < "$1")
    fi
    if [ "${digest%% *}" != "$2" ]; then
        echo "Unexpected $3. Review the Accord object worker and its short-array bindings." >&2
        exit 1
    fi
}

cat < "$1" > "$work/input"
check "$work/input" 7d50a9ba2d0d6f5b5761f9d2a2ce2795c388907dc9bf77fea78a3593fadcc0f6 'store source'
sed '1d;s/(export run)/(export)/' "$work/input" > "$work/full"

# Only five definitions need different array types. Keep the original key
# grammar and size limit for names. Tighten the payload preconditions to
# 64 KiB. All independent helpers keep their original IDs and bodies.
sed -nE '/\(label (valid_key|key_for|sha256|schedule|padded)\)/p' "$work/full" > "$work/selected"
sed '
    /(label valid_key)/s/(array u8 16777292)/(array u8 76)/
    /(label valid_key)/!s/(le size (u32 16777216))/(le size (u32 65536))/
    s/(array u8 16777292)/(array u8 65536)/
    s/(label /(label store_short_/
    s/@00f33baf1798017faffb271285555ae1/@d494e4f9df178768ba690c7b7af45cca/g
    s/@fd9648dd74340eb3b918e4a68e36558d/@6465e3730a692dfbf7ab885badf936c9/g
    s/@2f163b669996b2f249767614b96af2c4/@87dc1b44c39cc11958a77970abe69761/g
    s/@0143af22b398b63bb96239935ec7abe0/@22b9fbc149ca97fcd42bffe5bc1c41e2/g
    s/@199e6330121a066e0165de36ca3ea787/@f64142049f89fb3b6a2299c67e0afaba/g
' "$work/selected" > "$work/small"
sort "$work/full" "$work/small" > "$work/combined"
check "$work/combined" 9c7c9d82d4c37fbbffba71ab45b1d11e7889d1ad03d7b3d5a6bf3f1cb0214f54 'store bindings'
cat "$work/combined"
