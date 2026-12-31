#!/usr/bin/env python3
"""Compare helpers against independently expressed answers over their full domains."""

import unittest

from support import CHECKER, INSPECTOR, READER, ROOT, Scenario


class References(Scenario):
    def compare(self, src, label, count, body):
        other = self.change(src, self.snapshot(src, label), f"(set {label} (body {body}))")
        self.scalar(src, label, other, checked=count, admitted=count)

    def test_packed_signature(self):
        # Count the bits without bit_width or a loop in the checked program.
        # Each two-bit field means absent, bool, byte or word.
        total = "(u32 0)"
        for i in range(0, 16, 2):
            field = (f"(let code (band (shr sig {i}) (u32 3)) "
                     "(if (le code (u32 1)) code (if (eq code (u32 2)) (u32 8) (u32 32))))")
            total = f"(add {total} {field})"
        self.compare(CHECKER, "input_bits", 2**32, total)

    def test_reader_and_inspector(self):
        self.compare(READER, "digit", 256, "(and (eq (shr ch 4) 3) (le (band ch 15) 9))")
        self.compare(READER, "letter", 256, """
            (or (eq ch 95)
              (and (eq (shr ch 5) 3)
                (and (gt (band ch 31) 0) (le (band ch 31) 26))))""")
        self.compare(INSPECTOR, "permission", 2**24,
                     "(if (eq (bor (bnot mask) flags) (bnot mask)) 45 letter)")
        self.compare(INSPECTOR, "fits", 2**96,
                     "(and (le size (bnot offset)) (le (add offset size) used))")
        # For alignment 2**i, only the lowest i address bits must match.
        choices = "false"
        for i in range(31, 0, -1):
            choices = (f"(or (and (eq a (u32 {2**i})) "
                       f"(eq (shl offset {32-i}) (shl address {32-i}))) {choices})")
        self.compare(INSPECTOR, "aligned", 2**96, f"(or (le a (u32 1)) {choices})")

    def test_bootstrap_grammar(self):
        # The two frozen bootstrap compilers must agree on valid child positions.
        # The original planner has an older grammar and a separate identity.
        mac = self.apple_bootstrap_source()

        def bounded(path):
            return self.change(path, self.snapshot(path, "child_role"), """
                (set child_role
                  (contract (in (owner u8) (op u8) (index u32) (total u32))
                    (out u8) (require (gt total index)) (ensure true)))""", path.name + ".bounded")

        positions = 604462909666577098997760
        self.scalar(bounded(ROOT / "bootstrap/planner.apace"), "child_role", admitted=positions)
        self.scalar(bounded(ROOT / "compiler/b.apace"), "child_role", bounded(mac),
                    admitted=positions, admitted_after=positions, returned=0)

    def test_address_widths(self):
        mac = self.apple_bootstrap_source()
        # Inline a separate formula for both routes through the address-width helpers.
        # One branch calls immediate_words directly, the other through slot_words.
        self.compare(mac, "address_words", 2**33, """
            (let halves
              (if (or (eq (shr offset 16) (u32 0)) (eq (shl offset 16) (u32 0))) (u32 1) (u32 2))
              (if indirect
                (if (gt offset (u32 2147483647)) (u32 1)
                  (if (or (le offset (u32 16380)) (gt offset (u32 536870911)))
                    (u32 2) (add (u32 2) halves)))
                (if (le offset (u32 4095)) (u32 1) (add halves (u32 1)))))""")

        # Count 16-word transfers and separate 4-word, 2-word and 1-word tails.
        # The loop count fits one immediate if either half of the word is zero.
        self.compare(mac, "copy_width", 2**32, """
            (let groups (div words (u32 16))
            (let tail (rem words (u32 16))
            (let leading
              (if (le groups (u32 1)) (mul groups (u32 2))
                (if (or (le groups (u32 65535)) (eq (rem groups (u32 65536)) (u32 0)))
                  (u32 5) (u32 6)))
              (add leading
                (add (if (le (u32 4) tail) (u32 2) (u32 0))
                  (add (if (le (u32 2) (rem tail (u32 4))) (u32 2) (u32 0))
                       (mul (rem tail (u32 2)) (u32 2))))))))""")

        # Two addresses in ascending order are separated by less than a block
        # exactly when (b-1)-a is smaller than 63. No wrapping addition is needed.
        self.compare(mac, "close_copy", 2**96, """
            (if (or (le b a) (eq (shr words 5) (u32 0))) false
                (le (sub (sub b (u32 1)) a) (u32 62)))""")
        # The high bit of d distinguishes an immediate from a slot on binary operations.
        self.compare(mac, "last_use", 2**168, """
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
              (or (and left (eq slot a)) (and right (eq slot b))))))""")


if __name__ == "__main__":
    unittest.main()
