#!/bin/sh
# Compare real helpers with separately expressed answers on their full domains.
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-reference.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
a=apps/author/apace-author
reader=apps/author/author.apace
inspector=apps/inspect/inspect.apace

compare() {
    "$a" focus "$1" "$2" > "$work/focus"
    base=$(awk 'NR == 1 { print $2 }' "$work/focus")
    {
        printf '(change %s (set %s (body ' "$base" "$2"
        cat
        echo ')))'
    } > "$work/proposal"
    "$a" change "$1" < "$work/proposal" > "$work/other"
    if ! "$a" scalar "$1" "$2" "$work/other" --json > "$work/decision" ||
        ! grep -Fq '"status":"established"' "$work/decision" ||
        ! grep -Fq "\"checked\":$3,\"admitted\":$3," "$work/decision"; then
        echo "Could not establish the $2 reference on all $3 inputs." >&2
        cat "$work/decision" >&2
        exit 1
    fi
    printf '%s matched the reference on %s inputs.\n' "$2" "$3"
}

# Decimal bytes start with nibble 3. Lowercase letters are the first
# 26 nonzero offsets within the block starting at 96. Also allow underscore.
compare "$reader" digit 256 <<'END'
(and (eq (shr ch 4) 3) (le (band ch 15) 9))
END
compare "$reader" letter 256 <<'END'
(or (eq ch 95)
  (and (eq (shr ch 5) 3)
    (and (gt (band ch 31) 0) (le (band ch 31) 26))))
END

# A selected bit changes the complement of the mask when ORed into it.
compare "$inspector" permission 16777216 <<'END'
(if (eq (bor (bnot mask) flags) (bnot mask)) 45 letter)
END

# Form the end address only after ruling out overflow.
words=79228162514264337593543950336
compare "$inspector" fits "$words" <<'END'
(and (le size (bnot offset)) (le (add offset size) used))
END

# Explicitly list all permitted alignments. For 2^i, shifting left by
# 32-i discards every bit except the i bits that must agree.
awk 'BEGIN {
    printf "(or (le a (u32 1)) "
    for (i = 1; i < 32; i++)
        printf "(or (and (eq a (u32 %.0f)) (eq (shl offset %d) (shl address %d))) ", 2^i, 32-i, 32-i
    printf "false"
    for (i = 0; i < 32; i++) printf ")"
    print ""
}' > "$work/alignment"
compare "$inspector" aligned "$words" < "$work/alignment"
