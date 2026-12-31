#!/usr/bin/env python3
"""Quoted text is a reversible spelling of ordinary byte arrays."""

import sys
import unittest

sys.dont_write_bytecode = True
from support import AuthorTest, revision

MESSAGE = r'''(apace 0)
(fn show (export run)
  (contract (in (input (array u8 0)) (used u32))
    (out (pair u8 (pair (array u8 12) u32)))
    (require true) (ensure true))
  (body (pair 0 (pair (bytes 12 "A\n\x00\t\"\\\r\xFf()") (u32 12)))))
'''


class ByteArrays(AuthorTest):
    def setUp(self):
        super().setUp()
        self.base = self.save("base", self.author("init", self.save("message", MESSAGE)))
        self.short = self.save("short", self.author("compact", self.base))
        self.view = self.author("focus", self.short, "show")
        self.rev = revision(self.view)

    def body(self, expression, count=0):
        return f"(change {self.rev} (set show (body (pair 0 (pair {expression} (u32 {count}))))))\n"

    def test_round_trip(self):
        self.assertIn(r'(bytes 12 "A\n\x00\t\"\\\r\xff()")', self.short.read_text())
        self.assertEqual(self.author("canon", self.short), self.base.read_text())
        self.assertEqual(self.author("format", self.short), self.short.read_text())
        self.author("check", self.short)
        program = self.work / "program"
        self.author("build", self.short, program)
        self.assertEqual(self.invoke(program).stdout, b'A\n\0\t"\\\r\xff()\0\0')

    def test_snapshot_uses_original_bytes(self):
        self.assertIn(r'(bytes 12 "A\n', self.view)
        change = self.body('(bytes 12 "hi")', 2)
        self.reject("Stale snapshot", "change", self.base, data=change)
        draft = self.save("draft", self.author("change", self.short, data=change))
        self.author("check", draft)
        self.assertIn("(put (put (fill u8 12 0) 0 104) 1 105)", draft.read_text())
        self.assertIn('"definitions":[]', self.author("impact", self.base, self.short, "--json"))

    def test_bindings_and_sparse_arrays(self):
        ordinary = self.author("canon", "compiler/fixtures/borrow.apace")
        compact = self.author("compact", self.save("ordinary", ordinary))
        self.assertEqual(self.author("canon", "-", data=compact), ordinary)
        change = self.body('(let bytes (bytes 12 "ready") (put bytes used 0))')
        binding = self.save("binding", self.author("change", self.short, data=change))
        self.author("check", binding)
        compact = self.author("compact", binding)
        self.assertEqual(self.author("canon", "-", data=compact), binding.read_text())

        sparse = "(put (fill u8 8192 0) 251 9)"
        draft = self.author("change", self.short, data=self.body(sparse))
        self.assertIn(sparse, self.author("compact", self.save("sparse", draft)))

    def test_literals(self):
        for expression, reason in [
            (r'(bytes 12 "\q")', "Invalid byte escape"),
            (r'(bytes 12 "\x1")', "Invalid byte escape"),
            ('(bytes 1 "ab")', "exceeds the array length"),
            ('(bytes 01 "a")', "decimal array length"),
            ('(bytes 4294967296 "a")', "decimal array length"),
            ('(bytes 12 "a" "b")', "Expected (bytes"),
            ('(bytes 300 "' + "a" * 253 + '")', "252 bytes"),
        ]:
            with self.subTest(expression=expression):
                self.reject(reason, "change", self.short, data=self.body(expression))
        self.author("change", self.short, data=self.body(r'(bytes 12 "a\n")'))
        empty = self.author("change", self.short, data=self.body('(bytes 12 "")'))
        self.assertIn("(pair (fill u8 12 0) (u32 0))", empty)

    def test_every_byte(self):
        # Leave enough nesting depth for the function around each initializer.
        for start in (0, 128):
            raw = bytes(range(start, start + 128))
            expression = self.author("bytes", "128", data=raw).strip()
            text = "".join(f"\\x{byte:02x}" for byte in raw)
            actual = self.author("change", self.short, data=self.body(f'(bytes 128 "{text}")'))
            self.assertEqual(actual, self.author("change", self.short, data=self.body(expression)))
            compact = self.author("compact", self.save("actual", actual))
            self.assertEqual(self.author("canon", "-", data=compact), actual)

    def test_expansion_and_positions(self):
        many = self.save("many", '(bytes 1 "a")\n' * 180000)
        self.reject("Expanded source exceeds 4 MiB", "canon", many)
        error = self.short.read_text().replace("(u32 12)", "(u32 012)")
        line, text = next((i, s) for i, s in enumerate(error.splitlines(), 1) if "012" in s)
        where = f"{line}:{text.index('012') + 1}:"
        self.assertIn("Remove leading zeros", self.reject(where, "check", self.save("error", error)))


if __name__ == "__main__":
    unittest.main()
