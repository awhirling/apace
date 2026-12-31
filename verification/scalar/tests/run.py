#!/usr/bin/env python3
"""Exercise scalar verdicts, exact counts, witnesses and cross-program comparisons."""

import re
import struct
import unittest

from support import CHECKER, HERE, INSPECTOR, READER, REVERSE, ROOT, Scenario


class Scalar(Scenario):
    def subject(self, body, args="(x u8)", out="u8", require="true", ensure="true", name="base"):
        # An unused function in a complete program must still be checked.
        return self.write(name, REVERSE.read_text() +
                          f"(fn @331220a937923568715eb421003d7bca (label test) (export) "
                          f"(contract (in {args}) (out {out}) (require {require}) "
                          f"(ensure {ensure})) (body {body}))\n")

    def test_application_helpers(self):
        self.assertEqual(self.author("format", CHECKER), CHECKER.read_text())
        self.scalar(READER, "digit", checked=256, admitted=256)
        draft = self.change(READER, self.snapshot(READER, "digit"),
                            "(set digit (body (and (le 49 ch) (le ch 57))))")
        self.refuted("ensure", READER, "digit", draft, failing_inputs=1,
                     example={"input": [48], "returned": False})

        self.scalar(INSPECTOR, "permission", checked=2**24, admitted=2**24)
        source = INSPECTOR.read_text()
        draft.write_text(source.replace(") 45 letter", ") 46 letter"))
        self.refuted("ensure", INSPECTOR, "@89f6729eb1f8569da83c9e742f58429e", draft,
                     failing_inputs=1679616)
        self.scalar(INSPECTOR, "aligned")
        self.scalar(INSPECTOR, "fits", checked=2**96)
        self.refuted("ensure", INSPECTOR, "fits", "-",
                     input=source.replace("(le offset used)", "(gt used offset)"),
                     failing_inputs=2**32, example={"input": [0, 0, 0], "returned": False})
        draft.write_text(source.replace("(and (le offset used) (le size (sub used offset)))",
                                        "(le size (sub used offset))"))
        self.refuted("body_fault", INSPECTOR, "fits", draft, side="draft",
                     failing_inputs=39614081247908796759917199360)
        draft.write_text(source.replace("(label fits)", "(label renamed)")
                         .replace("(label aligned)", "(label fits)"))
        self.scalar(INSPECTOR, "fits", draft, returned=0)
        self.unknown("signature", INSPECTOR, "word")
        self.unknown("missing_target", INSPECTOR, "fits", HERE / "cases.apace")
        self.unknown("invalid_program", "compiler/fixtures/cycle.apace", "left")

    def test_compiler_c_views(self):
        # C checks the full program even though scalar proofs skip view parameters.
        source = (ROOT / "compiler/c/tests/views.apace").read_text()
        helpers = self.author("canon", HERE / "impact.apace").splitlines()
        low_bits = next(line for line in helpers if "(label low_bits)" in line)
        program = self.write("with-views", source + low_bits + "\n")
        self.scalar(program, "low_bits", checked=256, admitted=256)
        self.unknown("signature", program, "read")
        self.report("scalar", program, "--all", excluded=3, established=1, refuted=0, unknown=0)
        invalid = program.read_text().replace("(view data 2 4)", "(view data false 4)")
        self.unknown("invalid_program", "-", "low_bits", input=invalid)

    def test_native_counts_and_guarantees(self):
        # Compare the symbolic count with an independent native loop over every pair.
        cases = HERE / "cases.apace"
        hits, = struct.unpack("<I", self.native(cases))
        self.assertEqual(hits, 60704)
        source = self.author("canon", cases)
        base = self.write("base", source)
        draft = self.write("draft", re.sub(r"(\(label mix\).*?)\(body .*", r"\1(body 0))", source))
        self.refuted("returned", base, "mix", draft, returned=hits)
        self.scalar(cases, "total", admitted=32896)
        draft.write_text(source.replace("(ensure (eq result (add x y)))", "(ensure true)"))
        self.refuted("added", base, "total", draft, returned=0, added_pairs=8388480, removed_pairs=0)
        self.refuted("removed", draft, "total", base, added_pairs=0, removed_pairs=8388480)
        draft.write_text(source.replace("(ensure (eq result x))", "(ensure true)"))
        self.refuted("added", base, "wide", draft, added_pairs=2**128 - 2**96)
        draft.write_text(source.replace("(label total)", "(label mix)"))
        self.unknown("ambiguous_target", draft, "mix")

    def test_signatures_and_domains(self):
        base = self.subject("true", args="", out="bool", ensure="result")
        self.scalar(base, "test", checked=1, admitted=1)
        draft = self.subject("true", out="bool", name="draft")
        self.unknown("interface", base, "test", draft)
        base = self.subject("true", out="bool", require="(gt x 0)")
        self.refuted("gained", base, "test", draft, gained=1)
        self.refuted("lost", draft, "test", base, lost=1)
        base = self.subject("(not (not b))", "(b bool) (x u8)", "bool", ensure="(eq result b)")
        self.scalar(base, "test", checked=512, admitted=512)
        draft = self.subject("(if c true false)", "(c bool) (y u8)", "bool",
                             ensure="(eq result c)", name="draft")
        self.scalar(base, "test", draft)
        self.refuted("empty_domain", self.subject("x", require="false"), "test")
        self.refuted("require_fault", self.subject("x", require="(eq (sub x 1) 0)"), "test",
                     example={"input": [0]})
        report = self.refuted("post_fault", self.subject("x", ensure="(le x (add result 1))"),
                              "test", failing_pairs=256)
        self.assertEqual(report["example"]["result"], 255)
        base = self.subject("(u32 1)", "(x u32) (y u32) (z u32)", "u32",
                            ensure="(eq result (shl result (u32 32)))")
        self.refuted("post_fault", base, "test", failing_pairs=2**128)
        self.refuted("ensure", self.subject("x", ensure="(eq result 0)"), "test", failing_inputs=255)
        base = self.subject("flag", "(x u32) (y u32) (z u32) (flag bool)", "bool")
        self.scalar(base, "test", checked=2**97)

    def test_eight_full_words(self):
        args = " ".join(f"({name} u32)" for name in "abcdefgh")
        base = self.subject("h", args, "u32", ensure="(eq result h)")
        self.scalar(base, "test", checked=2**256, admitted=2**256)
        draft = self.subject("(bxor h (u32 0))", args, "u32", ensure="(eq result h)", name="draft")
        self.scalar(base, "test", draft, returned=0)
        draft = self.subject("h", args, "u32", name="draft")
        self.refuted("added", base, "test", draft, added_pairs=2**288 - 2**256)
        base = self.subject("a", args, "u32", ensure="(eq result (shl result (u32 32)))")
        self.refuted("post_fault", base, "test", failing_pairs=2**288)

        # One failing pair forces the witness to visit all 288 ranks.
        maximum = 2**32 - 1
        gate = f"(eq result (u32 {maximum}))"
        for name in "hgfedcba":
            gate = f"(and (eq {name} (u32 {maximum})) {gate})"
        base = self.subject("a", args, "u32", ensure=f"(if {gate} (eq result (add result (u32 1))) true)")
        self.refuted("post_fault", base, "test", failing_pairs=1,
                     example={"input": [maximum] * 8, "result": maximum})
        base = self.subject("(add h (u32 1))", args, "u32")
        self.refuted("body_fault", base, "test", failing_inputs=2**224,
                     example={"input": [0] * 7 + [maximum]})
        base = self.subject("h", args, "u32")
        draft = self.subject("(if (eq h (u32 2147483648)) (u32 7) h)", args, "u32", name="draft")
        self.refuted("returned", base, "test", draft, returned=2**224,
                     example={"input": [0] * 7 + [2**31], "before": 2**31, "after": 7})

    def test_work_limits_and_strictness(self):
        # Computing this expression is expensive. Merely checking it for faults is cheap.
        wide = "(eq (shl x 16) y)"
        args = "(x u32) (y u32)"
        base = self.subject(wide, args, "bool")
        self.scalar(base, "test", checked=2**64, admitted=2**64)
        draft = self.subject("false", args, "bool", name="draft")
        self.unknown("work_limit", base, "test", draft)
        self.unknown("work_limit", self.subject(wide, args, "bool", ensure="result"), "test")
        base = self.subject(f"(let ignored (sub x (u32 1)) {wide})", args, "bool")
        self.refuted("body_fault", base, "test", failing_inputs=2**32, example={"input": [0, 0]})
        for body, out, witness in [
            ("(let unused (add x 1) x)", "u8", 255),
            ("(convert u8 (add (convert u32 x) (u32 1)))", "u8", 255),
            ("(let top (eq x 255) (and top (eq (add x 1) 0)))", "bool", 255),
            ("(or (gt x 0) (eq (div 1 x) 0))", "bool", 0),
        ]:
            self.refuted("body_fault", self.subject(body, out=out), "test",
                         failing_inputs=1, example={"input": [witness]})
        for body, count in [("(shl x (u32 256))", 256),
                            ("(if (gt x 0) (shr x 8) 0)", 255),
                            ("(let shift (band x 15) (shl 1 shift))", 128)]:
            self.refuted("body_fault", self.subject(body), "test", failing_inputs=count)
        self.refuted("body_fault", self.subject("(add x (u32 1))", "(x u32)", "u32"), "test",
                     example={"input": [2**32 - 1]})
        base = self.subject("(or (eq x 0) (and (le x 7) (gt (shr 255 x) (sub x 1))))", out="bool")
        self.scalar(base, "test")
        base = self.subject("(if true x (loop (v x) (i (range x)) (next v) (finish v)))")
        self.unknown("expression", base, "test")
        self.scalar(self.subject("(if (gt x 0) (div 1 x) 0)"), "test")
        self.refuted("ensure", self.subject("(bxor x 255)", ensure="false"), "test",
                     example={"input": [0], "returned": 255})

    def test_loop_oracle(self):
        # Count bits below a cutoff. Independently divide by two and take remainders
        # on every byte pair in a native executable.
        loops = HERE / "loops.apace"
        self.assertEqual(self.author("format", loops), loops.read_text())
        draft = self.change(loops, self.snapshot(loops, "prefix"), """
          (set prefix
            (body
              (loop (ones 0) (i (range 8))
                (if (gt i n)
                  (stop ones)
                  (let mask (shl 1 i)
                    (if (eq (band x mask) 0) (next ones) (next (add ones 1)))))
                (finish ones))))""")
        self.assertEqual(self.native(loops), bytes(4))
        hits, = struct.unpack("<I", self.native(draft))
        self.assertEqual(hits, 1024)
        self.refuted("returned", loops, "prefix", draft, checked=65536, admitted=65536, returned=hits)

    def test_loop_evaluation(self):
        for body in [
            "(loop (v x) (i (range 0)) (next (div x 0)) (finish v))",
            "(loop (v x) (i (range 3)) (if (eq i 0) (stop x) (next (add v 1))) (finish (div x 0)))",
            "(loop (v 0) (i (range (u32 4294967295))) (if (eq x 0) (stop v) (stop x)) (finish 0))",
        ]:
            self.scalar(self.subject(body, ensure="(eq result x)"), "test")
        # Reachable initializers, assignments, local bindings and tests are strict.
        for body in [
            "(loop (s (add x 1)) (i (range 0)) (next s) (finish 0))",
            "(loop (s x) (i (range 2)) (if (eq i 0) (next (add s 1)) (stop 0)) (finish 0))",
            "(loop (s x) (i (range 1)) (let unused (add x 1) (next s)) (finish 0))",
            "(loop (s x) (i (range 1)) (if (eq (add x 1) 0) (next 0) (next 0)) (finish 0))",
        ]:
            self.refuted("body_fault", self.subject(body), "test",
                         failing_inputs=1, example={"input": [255]})
        base = self.subject("(loop (s x) (i (range 3)) (next (add s 1)) (finish 0))")
        self.refuted("body_fault", base, "test", failing_inputs=3)
        # An inner loop can bind operator names and see the outer item and state.
        base = self.subject("""(loop (shl x) (i (range (u32 4)))
            (next (loop (inner shl) (convert (range (u8 3)))
              (next (bxor inner (add (convert u8 i) convert))) (finish inner)))
            (finish shl))""", ensure="(eq result (bxor x 4))")
        self.scalar(base, "test")
        base = self.subject("""(loop (v x) (i (range 7))
            (if (eq v 255) (stop true) (next (add v 1))) (finish false))""",
                            out="bool", ensure="(eq result (gt x 248))")
        self.scalar(base, "test")
        base = self.subject("""(loop (v true) (i (range 4))
            (if (eq x i) (stop (if v 1 2)) (next (not v))) (finish 0))""",
                            ensure="(eq result (if (gt x 3) 0 (if (eq (band x 1) 0) 1 2)))")
        self.scalar(base, "test")

    def test_expression_limits(self):
        for body in [
            "(loop (s x) (i (range x)) (next s) (finish s))",
            "(loop (s x) (i (range 0)) (next (first (pair x x))) (finish s))",
            "(loop (s x) (i (range (u32 4294967295))) (next s) (finish s))",
        ]:
            self.unknown("expression", self.subject(body), "test")
        # The expanded loop leaves room for two more expressions.
        repeat = "(loop (v true) (i (range 198)) (next v) (finish v))"
        self.scalar(self.subject(f"(not (not {repeat}))", "", "bool"), "test")
        self.unknown("expression", self.subject(f"(not (not (not {repeat})))", "", "bool"), "test")

        # A 497-node guarantee is read twice. One require and three body nodes
        # use the last four of 998 expression slots.
        tree = limit = "true"
        for depth in range(1, 8):
            tree = f"(and {tree} {tree})"
            if depth >= 3:
                limit = f"(and {limit} {tree})"
        self.scalar(self.subject("(not (not true))", "", "bool", ensure=limit), "test")
        self.unknown("expression", self.subject("(not (not (not false)))", "", "bool", ensure=limit), "test")
        many = f"(and {tree} {tree})"
        self.unknown("expression", self.subject("true", "", "bool", ensure=many), "test")
        base = self.subject(f"(if true (if true {many} {many}) {many})", "", "bool")
        self.unknown("token_limit", base, "test")

    def test_arithmetic(self):
        # Compare every byte pair with repeated addition and subtraction, including faults.
        oracle = self.write("arithmetic", CHECKER.read_text().replace("(export run)", "(export)")
                            + (HERE / "arithmetic.apace").read_text())
        self.assertEqual(self.native(oracle), b"\x01")
        args = "(x u8) (y u8)"
        self.refuted("body_fault", self.subject("(mul x y)", args), "test", failing_inputs=63568)
        base = self.subject("(mul x y)", args, require="(or (eq y 0) (le x (div 255 y)))",
                            ensure="(eq result (mul x y))")
        self.scalar(base, "test", admitted=1968)
        for op in ("div", "rem"):
            self.refuted("body_fault", self.subject(f"({op} x y)", args), "test", failing_inputs=256)
            self.scalar(self.subject(f"({op} x y)", args, require="(gt y 0)"), "test", admitted=65280)
        base = self.subject("(if (eq y 0) x (add (mul (div x y) y) (rem x y)))", args,
                            ensure="(eq result x)")
        self.scalar(base, "test")
        self.refuted("body_fault", self.subject("(mul 0 (div x 0))"), "test", failing_inputs=256)
        report = self.refuted("post_fault", self.subject("1", ensure="(eq (div x result) x)"),
                              "test", failing_pairs=256)
        self.assertEqual(report["example"]["result"], 0)
        self.refuted("require_fault", self.subject("x", require="(eq (rem 1 x) 0)"), "test",
                     example={"input": [0]})

        # Include the last partial block of u32 values in a base-10 round trip.
        base = self.subject("x", "(x u32)", "u32")
        draft = self.subject("(add (mul (div x (u32 10)) (u32 10)) (rem x (u32 10)))",
                             "(x u32)", "u32", name="draft")
        self.scalar(base, "test", draft, returned=0)
        base = self.subject("(mul (u32 10) x)", "(x u32)", "u32", require="(le x (u32 429496730))")
        self.refuted("body_fault", base, "test", failing_inputs=1, example={"input": [429496730]})
        for op, answer in [("div", "(shr x 3)"), ("rem", "(band x (u32 7))")]:
            base = self.subject(f"({op} x (u32 8))", "(x u32)", "u32", ensure=f"(eq result {answer})")
            self.scalar(base, "test")
        self.unknown("work_limit", self.subject("(mul x y)", "(x u32) (y u32)", "u32"), "test")

    def test_real_definitions(self):
        self.scalar(CHECKER, "shifted_bit", checked=2**128, admitted=170141183618925556714099118722993094656)
        self.scalar("compiler/conformance/packets.apace", "marker", checked=65536, admitted=65536)
        mac = self.apple_bootstrap_source()
        for source, functions in [
            (mac, ("close_copy", "copy_width", "immediate_words")),
            (CHECKER, ("kind_width", "barrel_stages")),
            (READER, ("digit", "space", "letter", "task_mode", "name_token")),
        ]:
            for name in functions:
                self.scalar(source, name)
        inspector = self.write("inspect", self.command("apps/inspect/build.py", "--source").stdout.decode())
        self.scalar(inspector, "mach_zero")
        self.scalar(mac, "fault_at", checked=2**32, admitted=8)
        self.scalar(mac, "log_base", admitted=2017612633061982208)
        self.scalar(mac, "child_role", admitted=2**80)

        # A narrowed precondition must not hide a bad check at either corner.
        planner = self.write("planner", (ROOT / "verification/core.apace").read_text()
                             + (ROOT / "verification/check.apace").read_text())
        for label, admitted in [("row_at", 32), ("member", 2**37), ("byte_of", 2**34),
                                ("relative", 9223372043297226751), ("result_type", 2**33)]:
            self.scalar(planner, label, admitted=admitted)
        for label, admitted in [("fault_at", 1024), ("operand", 522240), ("number_at", 32768),
                                ("test_row", 15), ("bit_width", 38654705664)]:
            self.scalar(CHECKER, label, admitted=admitted)

    def test_helper_calls(self):
        calls = HERE / "calls.apace"
        self.scalar(calls, "choose", checked=512, admitted=512)
        snapshot = self.snapshot(calls, "choose")

        def edit(changes, name="draft"):
            return self.change(calls, snapshot, changes, name)

        draft = edit("(set choose (body (if active x 0)))")
        self.scalar(calls, "choose", draft)
        self.scalar(draft, "choose", calls)
        draft = edit("""(set choose (body (if active
                     (call restore (call predecessor x) (call predecessor x) 0) 0)))""")
        self.refuted("body_fault", calls, "choose", draft, side="draft", failing_inputs=1,
                     example={"input": [0, True]})
        # Arguments for unused parameters are still evaluated on the selected path.
        draft = edit("(set choose (body (if active (call keep x (add x 1)) 0)))")
        self.refuted("body_fault", draft, "choose", failing_inputs=1, example={"input": [255, True]})
        draft = edit("(set choose (body (if (and active (or true (eq (call predecessor 0) x))) x 0)))")
        self.scalar(calls, "choose", draft)
        # Nested calls to the same ID need independent bindings.
        draft = edit("""(set choose (body (if active (if (gt x 1)
          (call successor (call successor (call predecessor (call predecessor x)))) x) 0)))""")
        self.scalar(calls, "choose", draft)
        # A broken helper still blocks its caller, even if that call is unreachable.
        draft = edit("""(set choose (body (if active x (if false (call predecessor 1) 0))))
                        (set predecessor (body n))""")
        report = self.unknown("helper", calls, "choose", draft, side="draft")
        self.fields(report["helper"], label="predecessor", status="refuted", checked=256,
                    reason="ensure", failing_inputs=255)
        draft = edit("(set predecessor (body (loop (v n) (i (range 1)) (next (sub v 1)) (finish v))))")
        self.scalar(calls, "choose", draft)
        dynamic = "(set predecessor (body (loop (v n) (i (range n)) (next (sub v 1)) (finish v))))"
        report = self.unknown("helper", edit(dynamic), "choose")
        self.fields(report["helper"], status="unknown", reason="expression")
        draft = edit("(set choose (body (use extra predecessor) (if active x 0))) " + dynamic)
        self.scalar(draft, "choose")
        # Rebinding a local name to a different ID can alter valid calls.
        contract = "(set keep (contract (in (x u8) (ignored u8)) (out u8) (require true) (ensure true)))"
        base = edit("(set keep (body (use get predecessor) (if (eq x 0) 0 (call get x)))) " + contract,
                    "base")
        draft = edit("(set keep (body (use get successor) (if (eq x 255) 0 (call get x)))) " + contract)
        self.refuted("returned", base, "keep", draft, returned=65536)

    def test_call_graph_limit(self):
        for depth in (32, 33):
            rows = [REVERSE.read_text()]
            for i in range(1, depth + 1):
                body = f"(use proceed @71{i + 1:030d}) (call proceed)" if i < depth else "0"
                rows.append(f"(fn @71{i:030d} (label node{i}) (export) "
                            f"(contract (in) (out u8) (require true) (ensure true)) (body {body}))\n")
            chain = self.write("chain", "".join(rows))
            if depth == 32:
                self.scalar(chain, "node1")
            else:
                self.unknown("call_limit", chain, "node1")
        report = self.report("scalar", chain, "--all", code=1, established=32, refuted=0, unknown=1)
        self.assertIn("call_limit", [d["result"].get("reason") for d in report["definitions"]])
        # Referencing each helper twice keeps the graph small but doubles its expansion.
        doubled = chain.read_text().replace("(call proceed)", "(bor (call proceed) (call proceed))")
        shared = self.write("shared", doubled)
        self.scalar(shared, "node27")
        self.unknown("expression", shared, "node26")


if __name__ == "__main__":
    from batch import Batches
    from impact import Impact
    from reconcile import Reconciliation
    from references import References

    unittest.main()
