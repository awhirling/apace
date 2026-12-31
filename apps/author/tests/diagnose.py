#!/usr/bin/env python3
"""Check original positions, reserved names and unmatched parentheses."""

import sys
import unittest

sys.dont_write_bytecode = True
from support import AuthorTest, ROOT, REVERSE

NAMES = r'''(apace 0)
(fn @00000000000000000000000000000002
  (label same)
  (export run)
  (contract (in (src (array u8 1)) (resume u32))
    (out (pair u8 (pair (array u8 1) u32)))
    (require true) (ensure true))
  (body
    (let div (bytes 32 "\"(let issue 1 2)") (let done 0
      (pair 0 (pair src (u32 1)))))))
'''


class Diagnostics(AuthorTest):
    def test_names_after_quoted_expansion(self):
        # The escaped quote must keep "issue" inside the string.
        error = self.reject(':3:10: "same" is reserved.', "check", self.save("names", NAMES))
        self.assertIn(':5:37: "resume" is reserved.', error)
        self.assertIn(':9:50: "done" is reserved.', error)
        self.assertEqual(error.count("is reserved"), 3)
        valid = NAMES.replace("same", "entry").replace("let done", "let shl")
        self.author("check", "-", data=valid.replace("resume", "n"))

        # A reserved parameter must not change the role of the following type.
        bad = valid.replace("resume", "let").replace("(src (array", "(loop (array")
        error = self.reject('"loop" is reserved.', "check", "-", data=bad)
        self.assertIn('"let" is reserved.', error)
        self.assertEqual(error.count("is reserved"), 2)

    def test_literal_and_later_name(self):
        bad = NAMES.replace("same", "entry").replace("resume", "n")
        bad = bad.replace("(let div ", "(let div (u8 300) (let x ").rstrip() + ")\n"
        error = self.reject(":9:18: A u8 literal cannot exceed 255.", "check", "-", data=bad)
        self.assertIn('"done" is reserved.', error)

    def test_loop_and_match_binders(self):
        source = (ROOT / "compiler/fixtures/options.apace").read_text()
        source = source.replace("(sum_bytes 0)", "(all 0)").replace("(i (range 3))", "(done (range 3))")
        error = self.reject('"all" is reserved.', "check", "-",
                            data=source.replace("(some n)", "(some same)"))
        self.assertIn('"done" is reserved.', error)
        self.assertEqual(error.count('"same" is reserved'), 2)
        self.assertEqual(error.count("is reserved"), 4)

    def test_parentheses(self):
        change = f"(change {self.snapshot(REVERSE)}\n"
        error = self.reject("change:3:32: Unmatched parenthesis.", "change", REVERSE,
                            data=change + r'''  (set exchange
    (body (bytes 32 "((\"()")))
''')
        self.assertIn("Missing ')'.", error)
        self.assertIn("'set exchange'", error)
        self.reject("Close 'set exchange' before this edit.", "change", REVERSE,
                    data=change + "  (set exchange (body src)\n  (set reverse_input (label run)))\n")
        error = self.reject("Missing 3 closing parentheses.", "change", REVERSE,
                            data=change + "(set exchange (body (let x 0 x)\n")
        self.assertIn("'body' opened at 2:15.", error)
        self.reject("-:2:1: Unmatched parenthesis. Unexpected ')'.", "format", "-", data="(apace 0)\n)")


if __name__ == "__main__":
    unittest.main()
