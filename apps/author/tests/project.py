#!/usr/bin/env python3
"""Project snapshots, placement of parts and checked directory drafts."""

import sys
import unittest

sys.dont_write_bytecode = True
from support import AuthorTest, revision

HELPER_ID = "@00000000000000000000000000000003"
# A function and a type share a file with mixed line endings and no final LF.
HELPER = b"(apace 0)\r\n" + br'''(fn @00000000000000000000000000000003
  (label helper)  (export)
  (contract (in (arg u8)) (out u8) (require true) (ensure true))
  (body (at (bytes 4 "(\")") 0)))
(type @00000000000000000000000000000001 (label row) (shape (record (v u8))))'''
MAIN = b"""(apace 0)
(fn @00000000000000000000000000000002 (label main) (export run) (contract (in (src (array u8 1)) (used u32)) (out (pair u8 (pair (array u8 1) u32))) (require true) (ensure true)) (body (use local @00000000000000000000000000000003) (pair 0 (pair (put src 0 (call local 2)) used))))
"""
SOURCES = {"a b.apace": HELPER, "main.apace": MAIN, "blank.apace": b"\t", "note": b"ignore\n"}


class Projects(AuthorTest):
    def setUp(self):
        super().setUp()
        self.src = self.work / "source"
        self.src.mkdir()
        for name, data in SOURCES.items():
            (self.src / name).write_bytes(data)
        self.failure = self.work / "failure"

    def reject(self, *args, **kwargs):
        error = super().reject(*args, **kwargs)
        self.assertFalse(self.failure.exists())
        return error

    def test_rename_and_replace(self):
        self.author("check", self.src)
        rev = revision(self.author("focus", self.src, "helper", "main", "--shared"))
        self.assertIn(f"(index {rev}", self.author("list", self.src))
        self.assertIn("(direct main ", self.author("callers", self.src, "helper"))
        renamed = self.work / "renamed"
        self.author("change", self.src, "--out", renamed,
                    data=f"(change {rev} (set helper (label renamed)) (set main (label renamed)))\n")
        self.assertEqual((renamed / "a b.apace").read_bytes(), HELPER.replace(b"label helper", b"label renamed"))
        self.assertEqual((renamed / "blank.apace").read_bytes(), b"\t")
        self.assertFalse((renamed / "note").exists())
        self.reject("Ambiguous label", "focus", renamed, "renamed")
        current = revision(self.author("focus", renamed, HELPER_ID, "--body"))
        edited = self.work / "edited"
        self.author("replace", renamed, HELPER_ID, "0", current, "--out", edited, data="arg\n")
        self.assertEqual((edited / "main.apace").read_bytes(), (renamed / "main.apace").read_bytes())
        helper = (edited / "a b.apace").read_bytes()
        self.assertIn(b"(body arg)", helper)
        self.assertIn(b"(type @00000000000000000000000000000001", helper)
        self.author("check", edited)

        same = self.work / "same"
        self.author("change", self.src, "--out", same, data=f"(change {rev} (set main (label main)))\n")
        for name in ("a b.apace", "main.apace", "blank.apace"):
            self.assertEqual((same / name).read_bytes(), SOURCES[name])

    def test_add_and_reference_in_one_change(self):
        rev = self.snapshot(self.src)
        edits = f"""(change {rev}
 (set helper (body (call fresh arg)))
 (add (fn fresh (export) (contract (in (b u8)) (out u8) (require true) (ensure true)) (body b))))
"""
        args = ("change", self.src, "--out")
        self.reject("Choose --into", *args, self.failure, data=edits)
        self.reject("Usage", *args, self.failure, "--into", "../lost.apace", data=edits, status=2)
        for folder, target in (("add", "fresh.apace"), ("extend", "a b.apace")):
            out = self.work / folder
            self.author(*args, out, "--into", target, data=edits)
            self.assertIn("(label fresh)", (out / target).read_text())
            self.author("check", out)
            self.assertEqual((out / "main.apace").read_bytes(), MAIN)
        self.reject("new output directory", *args, self.work / "add", data=edits)
        error = self.reject("types", *args, self.failure, data=f"(change {rev} (set helper (body true)))\n")
        self.assertIn("a b.apace:5:", error)
        self.assertEqual({p.name: p.read_bytes() for p in self.src.iterdir()}, SOURCES)
        (self.src / "a b.apace").rename(self.src / "h.apace")
        self.reject("Stale snapshot", *args, self.failure, "--into", "new.apace", data=edits)

    def test_read_only_context(self):
        library = self.work / "library"
        (self.src / "a b.apace").rename(library)
        context = ("--context", library)
        rev = revision(self.author("focus", self.src, *context, "main", "--body"))
        args = ("change", self.src, *context, "--out")
        self.reject("read-only context", *args, self.failure,
                    data=f"(change {rev} (set helper (label hacked)))\n")
        change = f"(change {rev} (set main (label changed)))\n"
        client = self.work / "client"
        self.author(*args, client, data=change)
        self.author("check", client, *context)
        self.assertEqual(library.read_bytes(), HELPER)
        library.write_bytes(HELPER + b"\n")
        self.reject("Stale snapshot", *args, self.failure, data=change)

    def test_bad_files(self):
        link = self.src / "link.apace"
        link.symlink_to(self.src / "a b.apace")
        self.reject("regular", "list", self.src)
        link.unlink()
        bad = self.src / "bad.apace"
        bad.write_bytes(b"(apace 0)\x1e")
        self.reject("separator", "list", self.src)
        bad.write_bytes(b"(apace 0)\n(fn ")
        self.reject("bad.apace:2:5: Unmatched parenthesis.", "list", self.src)


if __name__ == "__main__":
    unittest.main()
