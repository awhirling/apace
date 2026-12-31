#!/usr/bin/env python3
"""Check authoring behavior, including the compiler and native reader boundaries."""

import os
from pathlib import Path
import re
import sys
import unittest

sys.dont_write_bytecode = True
from support import AuthorTest, FLIP, REVERSE, ROOT, revision
from bytes import ByteArrays
from diagnose import Diagnostics
from project import Projects
from selection import Selection
from tasks import Tasks

CYCLE = ROOT / "compiler/fixtures/cycle.apace"
EXCHANGE_ID = "@10c2a6fd09ac47038126bd6856af5c77"
REVERSE_ID = "@be55317a27744f08a522b08f10bb2f76"


class Authoring(AuthorTest):
    def test_canonical_roundtrip(self):
        # Preserve aliases and definition order even in the frozen B source.
        for path in [ROOT / "compiler/b.apace", ROOT / "bootstrap/planner.apace",
                     ROOT / "bootstrap/expander.apace", *sorted((ROOT / "compiler/fixtures").glob("*.apace")),
                     REVERSE, ROOT / "docs/fixtures/staged.apace", ROOT / "apps/inspect/inspect.apace"]:
            with self.subTest(path=path):
                pretty = self.save("pretty", self.author("format", path))
                self.assertEqual(self.author("canon", pretty).encode(), path.read_bytes())
        source = ROOT / "apps/author/author.apace"
        pretty = self.save("pretty", self.author("format", source))
        self.assertEqual(source.read_bytes(), pretty.read_bytes())
        self.author("check", pretty)
        self.author("check", "compiler/b.apace")
        self.author("check", "compiler/c/tests/views.apace")

    def test_errors_in_original_order(self):
        self.reject("call cycles", "check", CYCLE)
        self.reject("types", "check", "compiler/fixtures/nominal.apace")
        # Move the failing call ahead of the other records and change the layout.
        rows = CYCLE.read_text().splitlines(keepends=True)
        first = rows[-1].replace("(use left ", "(use left \n  ")
        reordered = self.save("reordered", rows[0] + first + "".join(rows[1:3]))
        self.reject(":3:3:", "check", reordered)
        broken = self.work / "broken"
        self.reject(":3:3:", "build", reordered, broken)
        self.assertFalse(broken.exists())

    def test_bytes(self):
        expr = self.author("bytes", "6", data=b"A\0\xff\n")
        self.assertEqual(expr, "(put (put (put (fill u8 6 0) 0 65) 2 255) 3 10)\n")
        for size in ("0", "4294967295"):
            self.assertEqual(self.author("bytes", size), f"(fill u8 {size} 0)\n")
        for bad in ("", "01", "-1", "1 2", "4294967296", "100000000000000000000"):
            self.reject("Expected a length", "bytes", bad)
        self.reject("exceeds the array length", "bytes", "1", data=b"A\0")
        self.reject("at most 252", "bytes", "300", data=b"A".rjust(253))

        # A full 252-byte prefix still fits in a body replacement.
        template = self.save("template", self.author("init", "-", data="""(apace 0)
(fn text (export)
  (contract (in) (out (array u8 254)) (require true) (ensure true))
  (body (fill u8 254 0)))
(fn main (export run)
  (contract (in (data (array u8 1)) (used u32))
    (out (pair u8 (pair (array u8 254) u32))) (require true) (ensure true))
  (body (pair 0 (pair (call text) (u32 254)))))
"""))
        prefix = b"A".rjust(250) + b"\xff\n"
        expression = self.author("bytes", "254", data=prefix).strip()
        change = f"(change {self.snapshot(template)} (set text (body {expression})))\n"
        filled = self.save("filled", self.author("change", template, data=change))
        emit = self.work / "emit"
        self.author("build", filled, emit)
        self.assertEqual(self.invoke(emit).stdout, prefix + b"\0\0")

    def test_forward_bindings_and_build(self):
        original = self.author("init", FLIP)
        src = self.save("source", original)
        self.assertEqual(self.author("init", src), original)
        view = self.author("focus", src, "main")
        self.assertIn("(type cell (shape (record (value u8))))", view)
        self.assertIn("(use invert invert)", view)
        self.assertIn("(in (entry $cell))", view)
        self.assertEqual(view.count("(body"), 1)
        rev = self.snapshot(src)
        self.assertEqual(revision(view), rev)
        self.author("check", src)
        change = f"""(change {rev}
  (set invert (body (call complement entry)))
  (add (fn complement (export)
    (contract (in (x $cell)) (out u8) (require true) (ensure true))
    (body (bnot (field x value))))))
"""
        extended = self.save("extended", self.author("change", src, data=change))
        self.author("check", extended)
        view = self.author("focus", extended, "invert")
        self.assertIn("(use complement complement)", view)
        self.assertIn("(in (x $cell))", view)
        self.assertNotIn("(fn main", view)

        formatted = self.save("flip.apace", self.author("format", src))
        program = self.work / "byte inverter"
        self.author("build", formatted, program)
        self.assertTrue(os.access(program, os.X_OK))
        if sys.platform == "darwin":
            self.invoke("codesign", "--verify", "--strict", program)
        self.assertEqual(self.invoke(program, data=b"A").stdout, b"\xbe")
        self.reject("new output path", "build", src, src)
        self.assertEqual(src.read_text(), original)
        missing, link = self.work / "missing", self.work / "link"
        link.symlink_to(missing)
        self.reject("new output path", "build", src, link)
        self.assertFalse(missing.exists())
        second = self.work / "second"
        self.author("build", "-", second, data=extended.read_bytes())
        self.assertEqual(self.invoke(second, data=b"A").stdout, b"\xbe")

    def test_old_binding_wins_over_namesake(self):
        old = revision(self.author("callers", REVERSE, "exchange"))
        change = f"""(change {old}
  (set exchange (label swapped))
  (set reverse_input (body (pair 0 (pair (call flip input) used))))
  (add (fn flip (export) (contract (in) (out bool) (require true) (ensure true)) (body true))))
"""
        changed = self.save("changed", self.author("change", REVERSE, data=change))
        self.assertIn(f"(use flip {EXCHANGE_ID})", changed.read_text())
        self.author("check", changed)
        self.reject("Stale snapshot", "change", changed, data=change)
        self.assertEqual(self.snapshot(REVERSE), old)
        change = f"(change {old} (set exchange (label reverse_input)))"
        duplicate = self.save("dup", self.author("change", REVERSE, data=change))
        self.reject("Ambiguous label", "focus", duplicate, "reverse_input")
        self.assertIn(f"(use flip {EXCHANGE_ID})", self.author("focus", duplicate, REVERSE_ID))
        self.reject("Ambiguous label", "callers", duplicate, "reverse_input")
        self.assertIn(f"(direct reverse_input {REVERSE_ID})", self.author("callers", duplicate, EXCHANGE_ID))

    def test_reachable_callers(self):
        unit = "(export) (contract (in (src (array u8 2))) (out (array u8 2)) (require true) (ensure true))"
        change = f"""(change {self.snapshot(REVERSE)}
  (add (fn twice {unit}
    (body (use go exchange) (use spare exchange) (call go (call go src)))))
  (add (fn bridge {unit} (body (call twice src))))
  (add (fn mixed {unit}
    (body (use route bridge) (use near exchange) (call route (call near src)))))
  (add (fn skipped {unit} (body (use idle exchange) src)))
  (add (fn detached {unit} (body (use exchange skipped) (call exchange src)))))
"""
        graph = self.save("graph", self.author("change", REVERSE, data=change))
        self.author("check", graph)
        callers = self.author("callers", graph, "exchange")
        self.assertEqual(callers, self.author("callers", "-", EXCHANGE_ID, data=graph.read_bytes()))
        self.assertEqual(callers.splitlines()[0], f"(callers {self.snapshot(graph)}")
        self.assertIn(f"(target exchange {EXCHANGE_ID})", callers)
        self.assertIn(f"(direct reverse_input {REVERSE_ID})", callers)
        self.assertIn("(direct twice @", callers)
        self.assertIn("(direct mixed @", callers)
        self.assertIn("(transitive bridge @", callers)
        self.assertRegex(callers, r"\(unused twice @.* spare\)")
        self.assertRegex(callers, r"\(unused skipped @.* idle\)")
        self.assertEqual(len(callers.splitlines()), 8)
        self.assertEqual(len(self.author("callers", graph, "reverse_input").splitlines()), 2)
        flip = self.save("flip", self.author("init", FLIP))
        self.reject("must be a function", "callers", flip, "cell")
        self.reject("Unknown definition", "callers", REVERSE, "absent")

    def test_no_self_callers_in_cycle(self):
        change = f"(change {self.snapshot(CYCLE)} (set left (body (call right))) (set right (body (call left))))"
        cycle = self.save("cycle", self.author("change", CYCLE, data=change))
        callers = self.author("callers", cycle, "left")
        self.assertIn("(direct right @", callers)
        self.assertEqual(len(callers.splitlines()), 3)

    def test_invalid_edits(self):
        old = self.snapshot(REVERSE)
        for body, reason in [("1 2", "exactly one"), ("(call missing)", "Unknown definition"),
                             ("(use x exchange) (use x exchange) 0", "Duplicate local")]:
            self.reject(reason, "change", REVERSE, data=f"(change {old} (set exchange (body {body})))")
        self.reject("Expected (change", "change", REVERSE, data=f"(change {old} (set exchange (body src))) extra")
        self.reject(":2:5: Invalid token", "canon", "-", data="(apace 0)\n(fn @0)")
        self.reject(":2:1: Unmatched", "format", "-", data="(apace 0)\n(")
        self.reject("Malformed definition", "canon", "-", data="(apace 0)\n()")
        src = REVERSE.read_text()
        twice = self.save("twice", src + src.splitlines(keepends=True)[-1])
        self.reject("Duplicate definition ID", "canon", twice)
        self.reject("Unbound call", "canon", "-", data=re.sub(r"\(use flip [^)]*\) ", "", src))
        flip = FLIP.read_text()
        self.reject("must be a function", "init", "-", data=flip.replace("(call invert entry)", "(call cell entry)"))
        self.reject("record type", "init", "-", data=flip.replace("$cell", "$main"))

    def test_compiler_diagnostic_positions(self):
        src = """(apace 0)
(fn @00000000000000000000000000000001
  (label start)
  (export run)
  (contract (in (src (array u8 1)) (n u32))
    (out (pair u8 (pair (array u8 1) u32)))
    (require true) (ensure true))
  (body (let issue
    0 (pair issue (pair src n)))))
"""
        error = self.reject(':8:14: "issue" is reserved.', "check", self.save("name", src))
        self.assertIn("             ^", error.splitlines())
        valid = src.replace("issue", "div")
        self.author("check", self.save("contextual", valid))
        bad = self.save("bad-name", valid.replace("(n u32)", "(resume u32)"))
        output = self.work / "unused-build"
        self.reject(':5:37: "resume" is reserved.', "build", bad, output)
        self.assertFalse(output.exists())
        self.reject("at most 128 bytes", "check", "-", data=valid.replace("label start", "label " + "a" * 129))
        for expr, hint in [("(u8 01)", "Remove leading zeros"), ("(u8 256)", "u8 literal cannot exceed 255"),
                           ("(u32 4294967296)", "u32 literal cannot exceed 4294967295")]:
            self.reject(hint, "check", "-", data=valid.replace("0 (pair div", f"{expr} (pair div"))
        malformed = valid.split("(body (let div")[0] + "(body (if true false)))\n"
        self.reject("Malformed expression", "check", "-", data=malformed)


def definition(i, name, body):
    return (f"(fn @{i:032x} (label {name}) (export) "
            f"(contract (in) (out u8) (require true) (ensure true)) (body {body}))\n")


class Capacity(AuthorTest):
    def test_small_reader_boundary(self):
        tools = ROOT / Path(os.environ.get("APACE_AUTHOR_BUILD", "apps/author/.build"))
        if not (tools / "author-small").exists():
            self.skipTest("This installation omits the optional small reader.")
        header = b"(c s" + b"0" * 64 + b" _ label use body focus index ())\n"
        src = REVERSE.read_bytes()
        padded = src.ljust(65524 - len(header) - 1)
        request = header + padded + b"\0"
        for reader in ("author", "author-small"):
            self.assertEqual(self.invoke(tools / reader, data=request).stdout, src)
        self.assertEqual(self.author("canon", self.save("padded", padded + b" ")).encode(), src)

    def test_reversed_ids_and_duplicate_labels(self):
        # Fill every slot with IDs sharing a long prefix. The lowest ID
        # requires the eleventh comparison in the binary search.
        rows = []
        for i in range(1, 1025):
            name = "shared" if i in (1, 512, 1024) else f"item{i}"
            body = "0"
            if i == 2:
                body = f"(use low @{1:032x}) (use mid @{512:032x}) (use high @{1024:032x}) (use other @{1023:032x}) (call low)"
            rows.append(definition(i, name, body))
        source = "(apace 0)\n" + "".join(reversed(rows))
        path = self.save("reverse", source)
        self.assertEqual(self.author("canon", path), "(apace 0)\n" + "".join(rows))
        view = self.author("focus", path, "item2")
        for alias, target in [("low", 1), ("mid", 512), ("high", 1024)]:
            self.assertIn(f"(use {alias} @{target:032x})", view)
        self.assertIn("(use other item1023)", view)
        self.reject("Ambiguous label", "focus", path, "shared")
        self.reject("Unknown definition", "list", "-",
                    data=source.replace(f"(use low @{1:032x})", f"(use low @{0:032x})"))
        self.reject("Duplicate definition ID", "canon", "-",
                    data=source.replace(f"(fn @{1:032x}", f"(fn @{1024:032x}"))

    def test_token_limit(self):
        # 524,276 tokens including 13 metadata tokens. Each full row
        # contributes 541. Trim 44 from the final row.
        expr = "0"
        for _ in range(7):
            expr = f"(bor {expr} {expr})"
        rows = [definition(i, f"item{i}", expr) for i in range(1, 969)]
        trimmed = expr.replace("(bor 0 0)", "0", 10).replace("(bor 0 0)", "(bnot 0)", 4)
        rows.append(definition(969, "item969", trimmed))
        entry = ("(fn @ffffffffffffffffffffffffffffffff (label main) (export run) "
                 "(contract (in (data (array u8 0)) (used u32)) (out (pair u8 (pair (array u8 0) u32))) "
                 "(require true) (ensure true)) (body (pair 0 (pair (fill u8 0 0) (u32 0)))))\n")
        limit = "(apace 0)\n" + "".join(rows) + entry
        pretty = self.author("format", self.save("limit", limit))
        self.assertEqual(self.author("canon", self.save("pretty", pretty)), limit)
        self.reject("Authoring capacity exceeded", "canon", "-", data=limit.replace("(bnot 0)", "(bor 0 0)", 1))

        large = self.save("large", "(apace 0)\n" + "".join(rows[:250]) + entry)
        change = f"""(change {self.snapshot(large)}
  (set item250 (body (call item1)))
  (add (type row (shape (record (n u8)))))
  (add (fn read_row (export)
    (contract (in (x $row)) (out u8) (require true) (ensure true))
    (body (field x n)))))
"""
        draft = self.save("draft", self.author("change", large, data=change))
        self.author("check", draft)
        self.assertIn("(in (x $row))", self.author("focus", draft, "read_row"))
        self.assertIn("(direct item250 @", self.author("callers", draft, "item1"))


class Declarations(AuthorTest):
    def test_sizes(self):
        sizes = FLIP.with_name("sizes.draft")
        program = self.save("sizes.apace", self.author("init", sizes))
        self.assertNotRegex(program.read_text(), r"\((const|template|of) ")
        self.author("build", program, self.work / "sizes")
        self.assertEqual(self.invoke(self.work / "sizes").stdout, b"X")
        # Split the first const keyword across two 8192-byte reads.
        padded = self.author("init", "-", data=b" " * 8178 + sizes.read_bytes())
        self.assertNotRegex(padded, r"\((const|template|of) ")
        self.author("check", self.save("padded.apace", padded))
        for old, new, reason in [
            ("(of read_byte (const count))", "(of missing (const count))", "Unknown template"),
            ("const count u32", "const count u8", "Expected u32"),
            ("const count u32", "const read_byte u32", "Duplicate constant"),
        ]:
            self.reject(reason, "init", "-", data=sizes.read_text().replace(old, new))
        instances = self.save("instances", self.author("canon", "compiler/c/tests/sizes.apace"))
        self.author("check", instances)

    def test_packet_layout(self):
        layout = FLIP.with_name("layout.draft")
        program = self.author("init", layout)
        self.assertEqual(len(program.splitlines()), 2)
        self.assertNotRegex(program, r"\((const|layout|call|use|byte_at|byte_put|offset|width|size_of) ")
        packet = self.work / "layout"
        self.author("build", self.save("layout.apace", program), packet)
        self.assertEqual(self.invoke(packet).stdout, bytes(485) + b"%\x00\x01")
        for old, new, reason in [
            ("(action 485 1)", "(action 486 1)", "overlap"),
            ("(retry (const last) 1)", "(retry (const last) 2)", "outside its layout"),
            ("(event_id 301 32)", "(event_id 301 0)", "empty"),
            ("byte_put event action src 0", "byte_put event action src 1", "Byte outside field"),
            ("byte_put event action", "byte_put event missing", "Unknown field"),
            ("action_code u8 37", "action_code u8 256", "out of range for u8"),
            ("last u32 487", "last u32 4294967295", "out of range for u32"),
            ("last u32 487", "last u32 (const packet_size)", "Circular constant"),
            ("last u32 487", "last u32 (const absent)", "Unknown constant"),
            ("array u8 (const packet_size)", "array u8 (const action_code)", "Expected u32"),
        ]:
            with self.subTest(reason=reason):
                self.reject(reason, "init", "-", data=layout.read_text().replace(old, new))
        wrong = layout.read_text().replace("(src (array u8 (size_of event)))", "(src (array u8 487))")
        draft = self.author("init", self.save("wrong.draft", wrong))
        self.author("check", self.save("wrong.apace", draft), status=1)


if __name__ == "__main__":
    unittest.main()
