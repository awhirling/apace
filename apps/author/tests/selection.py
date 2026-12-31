#!/usr/bin/env python3
"""Exercise selective focus, shared dependencies and expression edits."""

import re
import sys
import unittest

sys.dont_write_bytecode = True
from support import AuthorTest, FLIP, REVERSE, revision


class Selection(AuthorTest):
    def test_select_parts(self):
        body = self.author("focus", REVERSE, "reverse_input", "--body")
        self.assertIn("(use flip exchange)", body)
        self.assertNotRegex(body, r"\(contract|\(fn exchange")
        contracts = self.author("focus", "-", "reverse_input", "exchange", "--contract",
                                data=REVERSE.read_bytes())
        self.assertEqual(contracts.count("(contract"), 2)
        self.assertNotIn("(body", contracts)
        self.assertIn(f"(focus {revision(body)}", contracts)
        self.assertEqual(self.author("focus", REVERSE, "reverse_input", "--shared"),
                         self.author("focus", REVERSE, "reverse_input"))

    def test_navigate(self):
        tree = self.author("focus", REVERSE, "exchange", "--outline")
        self.assertIn("(0.0 put 3)", tree)
        self.assertNotIn("0.0.2", tree)
        self.assertIn("(0.0.2 at 2)", self.author("focus", REVERSE, "exchange", "--outline", "0.0"))
        self.assertIn("(expression 0.0.2 (at src 1))",
                      self.author("focus", REVERSE, "exchange", "--expression", "0.0.2"))
        self.assertIn("(call flip input)",
                      self.author("focus", REVERSE, "reverse_input", "--expression", "0.1.0.1"))
        self.reject("Use path", "focus", REVERSE, "exchange", "--expression", "0.01")

    def test_shared_dependencies(self):
        flip = self.save("flip", self.author("init", FLIP))
        invert = next(row.split()[1] for row in flip.read_text().splitlines() if "(label invert)" in row)
        shared = self.author("focus", flip, "main", "invert", invert, "--shared")
        self.assertEqual(shared.count("(fn invert"), 1)
        self.assertEqual(shared.count("(type cell"), 1)
        self.assertEqual(shared.count("(body"), 2)
        self.assertIn("(shape (record (value u8)))", self.author("focus", flip, "cell", "--contract"))
        self.reject("No body", "focus", flip, "cell", "--body")
        self.reject("Unknown definition", "focus", flip, "invert", "missing", "--shared")
        field = self.save("field", self.author("init", "-", data=FLIP.read_text().replace("value", "bytes")))
        self.assertIn("(at data 0)", self.author("focus", field, "main", "--expression", "0.1.1.0"))

    def test_aliases(self):
        # Preserve both the local alias and an unused alias.
        source = re.sub(r"\(use flip ([^)]*)\)", r"(use spare \1) (use flip \1)", REVERSE.read_text())
        aliases = self.save("with aliases", source)
        rev = revision(self.author("focus", aliases, "reverse_input", "--body"))
        changed = self.author("replace", aliases, "reverse_input", "0.1.0.1", rev,
                              data="(call flip\n  (call flip input))\n")
        self.assertEqual(changed, source.replace("(call flip input)", "(call flip (call flip input))"))
        self.author("check", self.save("changed", changed))
        rev = self.snapshot(REVERSE)
        noop = self.author("replace", REVERSE, "exchange", "0.0.2.1", rev, data="1")
        self.assertEqual(noop, REVERSE.read_text())
        inferred = self.author("replace", REVERSE, "reverse_input", "0.1.0.1", rev,
                               data="(call exchange input)\n")
        self.assertIn("(use exchange @10c2a6fd09ac47038126bd6856af5c77)", inferred)

    def test_sequential_bindings(self):
        args = ("replace", REVERSE, "exchange", "0", self.snapshot(REVERSE))
        chain = self.author(*args, data="""(let* ((saved (at src 0))
       (right (put src 1 saved)))
  (put right 0 (at src 1)))
""")
        self.assertIn("(body (let saved (at src 0) (let right (put src 1 saved) (put right 0 (at src 1)))))",
                      chain)
        self.author("check", self.save("chain", chain))
        self.reject("binding 1", *args, data="(let* ((bad src src)) bad)\n")
        self.reject("Expected (let*", *args, data="(let* ((x src)) x x)\n")
        self.reject("expression:2:8:", *args, data="(let* ((x src)\n       (y x\n")

    def test_duplicate_labels(self):
        rows = REVERSE.read_text().splitlines()
        left, right = rows[1].split()[1], rows[2].split()[1]
        duplicate = self.save("duplicate", REVERSE.read_text().replace("(label exchange)", "(label reverse_input)"))
        self.reject("Ambiguous label", "focus", duplicate, "reverse_input", "--outline")
        shared = self.author("focus", duplicate, right, left, "--shared")
        self.assertIn(f"(use flip {left})", shared)
        self.assertEqual(shared.count("(body"), 2)
        noop = self.author("replace", duplicate, right, "0.1.0.1", revision(shared), data="(call flip input)\n")
        self.assertEqual(noop, duplicate.read_text())

    def test_quoted_leaf(self):
        change = f'(change {self.snapshot(REVERSE)} (set exchange (body (bytes 2 ")("))))\n'
        expanded = self.save("expanded", self.author("change", REVERSE, data=change))
        quoted = self.save("quoted", self.author("compact", expanded))
        literal = self.author("focus", quoted, "exchange", "--expression", "0")
        self.assertIn('(bytes 2 ")(")', literal)
        self.reject("No expression", "focus", quoted, "exchange", "--expression", "0.0")
        escaped = self.author("replace", quoted, "exchange", "0", revision(literal), data=r'(bytes 2 "\")")')
        self.assertIn("(put (put (fill u8 2 0) 0 34) 1 41)", escaped)

    def test_invalid_replacements(self):
        rev = self.snapshot(REVERSE)
        stale = self.save("stale", REVERSE.read_text() + "\n")
        self.reject("Stale snapshot", "replace", stale, "exchange", "0", rev, data="src\n")
        self.reject("No expression", "replace", REVERSE, "exchange", "0.9", rev, data="src\n")
        for data, reason in [
            ("", "Supply one expression"),
            ("src src\n", "Supply one expression"),
            ("(at src 0\n", "Unmatched parenthesis"),
            ("src)) (set reverse_input (label renamed)\n", "Unexpected closing"),
            ('(bytes 2 ")(") (set reverse_input (label renamed))\n', "Supply one expression"),
            ('(bytes 2 "open)\n', "Unclosed string"),
            ("src\0junk", "Invalid byte"),
        ]:
            with self.subTest(data=data):
                self.reject(reason, "replace", REVERSE, "exchange", "0", rev, data=data)


if __name__ == "__main__":
    unittest.main()
