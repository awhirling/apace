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

# Count the bits in a packed scalar signature without calling bit_width
# or using a loop. Every two-bit field encodes absent, bool, u8 or u32.
awk 'BEGIN {
    sum = "(u32 0)"
    for (i=0; i<16; i+=2) {
        field = "(let code (band (shr sig " i ") (u32 3)) " \
            "(if (le code (u32 1)) code (if (eq code (u32 2)) (u32 8) (u32 32))))"
        sum = "(add " sum " " field ")"
    }
    print sum
}' > "$work/widths"
compare verification/scalar/checker.apace input_bits 4294967296 < "$work/widths"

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

# Compare the two B implementations on actual child positions. The
# frozen bootstrap planner has an older grammar and a separate identity.
compiler/macos/build.sh assemble --draft > "$work/mac.apace"
for file in compiler/b.apace bootstrap/planner.apace "$work/mac.apace"; do
    "$a" focus "$file" child_role > "$work/focus"
    base=$(awk 'NR == 1 { print $2 }' "$work/focus")
    copy=$work/${file##*/}.bounded
    "$a" change "$file" > "$copy" <<END
(change $base (set child_role
  (contract (in (owner u8) (op u8) (index u32) (total u32))
    (out u8) (require (gt total index)) (ensure true))))
END
done
"$a" scalar "$work/planner.apace.bounded" child_role --json > "$work/decision"
grep -Fq '"admitted":604462909666577098997760}' "$work/decision"
"$a" scalar "$work/b.apace.bounded" child_role "$work/mac.apace.bounded" --json > "$work/decision"
grep -Fq '"admitted":604462909666577098997760,"admitted_after":604462909666577098997760,' "$work/decision"
grep -Fq '"returned":0,' "$work/decision"
echo 'The compiler targets agree on child_role at every valid child position.'

# Inline a separate formula for both routes through the address-width helpers.
# One branch calls immediate_words directly, the other through slot_words.
compare "$work/mac.apace" address_words 8589934592 <<'END'
(let halves
  (if (or (eq (shr offset 16) (u32 0)) (eq (shl offset 16) (u32 0))) (u32 1) (u32 2))
  (if indirect
    (if (gt offset (u32 2147483647)) (u32 1)
      (if (or (le offset (u32 16380)) (gt offset (u32 536870911)))
        (u32 2) (add (u32 2) halves)))
    (if (le offset (u32 4095)) (u32 1) (add halves (u32 1)))))
END

# Count 16-word transfers and separate 4-word, 2-word and 1-word tails.
# The loop count fits one immediate if either half of the word is zero.
compare "$work/mac.apace" copy_width 4294967296 <<'END'
(let groups (div words (u32 16))
(let tail (rem words (u32 16))
(let leading
  (if (le groups (u32 1)) (mul groups (u32 2))
    (if (or (le groups (u32 65535)) (eq (rem groups (u32 65536)) (u32 0)))
      (u32 5) (u32 6)))
  (add leading
    (add (if (le (u32 4) tail) (u32 2) (u32 0))
      (add (if (le (u32 2) (rem tail (u32 4))) (u32 2) (u32 0))
           (mul (rem tail (u32 2)) (u32 2))))))))
END
# Two addresses in ascending order are separated by less than a block
# exactly when (b-1)-a is smaller than 63. No wrapping addition is needed.
compare "$work/mac.apace" close_copy 79228162514264337593543950336 <<'END'
(if (or (le b a) (eq (shr words 5) (u32 0))) false
    (le (sub (sub b (u32 1)) a) (u32 62)))
END

# Describe last-use operands directly by operation ranges. The high bit of
# d distinguishes an immediate from a slot on binary operations.
compare "$work/mac.apace" last_use 374144419156711147060143317175368453031918731001856 <<'END'
(let binary
    (or (and (le 17 op) (le op 25))
        (or (and (le 33 op) (le op 37)) (and (le 40 op) (le op 43))))
(let left
    (or (or (and (le 6 op) (le op 9)) (or (eq op 11) (eq op 12)))
    (or (or (and (le 16 op) (le op 25)) (and (le 32 op) (le op 43)))
    (or (or (eq op 50) (eq op 53))
    (or (and (eq c (u32 1)) (or (eq op 1) (eq op 13)))
    (or (and (eq c (u32 0)) (eq op 54))
        (and (gt b (u32 0)) (or (eq op 14) (eq op 15))))))))
(let right
    (or (and binary (eq (shr d 31) (u32 0)))
    (or (le 56 op)
        (or (eq (shr op 1) 13) (eq (shr op 1) 15))))
  (or (and left (eq slot a)) (and right (eq slot b))))))
