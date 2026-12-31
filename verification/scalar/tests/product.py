#!/usr/bin/env python3
"""Verify arrays, records, pairs, options and partial expressions."""

import unittest

from support import CHECKER, REVERSE, Scenario


LOOSE = "(set exchange (contract (in (src (array u8 2))) (out (array u8 2)) (require true) (ensure true)))"
EXCHANGE = "@10c2a6fd09ac47038126bd6856af5c77"


class Products(Scenario):
    def setUp(self):
        super().setUp()
        self.base = self.snapshot(REVERSE, "exchange")

    def edit(self, name, edits):
        return self.change(REVERSE, self.base, edits, name)

    def proof(self, *args, status="refuted", **expected):
        return self.report("prove", *args, code=1, status=status, **expected)

    def test_real_definitions(self):
        for src, name in [(REVERSE, "reverse_input"), ("compiler/fixtures/borrow.apace", "main"),
                          ("compiler/fixtures/options.apace", "choose"), (CHECKER, "choice"),
                          (CHECKER, "invert")]:
            self.author("prove", src, name)

    def test_reordered_writes(self):
        edit = "(set exchange (body (put (put src 1 (at src 0)) 0 (at src 1))))"
        draft = self.edit("reordered", edit)
        scope = f"(base {self.base}) (mode develop) (write exchange body) (preserve exports)"
        task = self.author("issue", REVERSE, input=f"(task reverse {scope})\n").strip()
        self.assertIn("Structured baseline", self.log)
        proposal = f"(change {self.base} (task {task}) {edit})\n"
        self.assertEqual(self.author("verify", REVERSE, task, input=proposal), draft.read_text())
        self.reject("Repair cases require a planner", "issue", REVERSE,
                    input=f"(task fix {scope} (replace reverse_input (when true) (expect none)))\n")
        self.report("impact", REVERSE, draft, established=2, refuted=0, unknown=0)
        self.assertEqual(self.author("reconcile", REVERSE, REVERSE, draft), draft.read_text())

    def test_projected_counterexample(self):
        wrong = self.edit("wrong", "(set exchange (body src))")
        example = {"input": {"src": [0, 128]}, "returned": [0, 128],
                   "condition": "(eq (at result 0) (at src 1))"}
        result = self.proof(wrong, "exchange", side="base", reason="ensure", example=example,
                            source_inputs=65536, failing_inputs=65280)
        self.assertIsInstance(result["projection"], dict)
        self.assertRegex(result["translation"], "^[0-9a-f]{64}$")
        text = self.author("prove", REVERSE, "exchange", wrong, code=1)
        self.assertIn("Draft exchange returned [0, 128] for src=[0, 128].", text)
        self.assertIn("Failed condition  (eq (at result 0) (at src 1))", text)
        self.assertNotRegex(text, "projection|inputs checked|returned value 0")
        result = self.proof(wrong, "reverse_input", status="unknown", reason="helper", side="base")
        self.fields(result["helper"], target=EXCHANGE, label="exchange", status="refuted",
                    reason="ensure", example=example)
        report = self.report("impact", REVERSE, wrong, code=1, established=0, refuted=1, unknown=1)
        rows = {row["label"]: row["result"] for row in report["definitions"]}
        self.fields(rows["exchange"], status="refuted", side="draft", reason="ensure", example=example)
        self.fields(rows["reverse_input"], reason="helper", side="draft")
        self.fields(rows["reverse_input"]["helper"], target=EXCHANGE, label="exchange")

    def test_guarantees_and_returned_values(self):
        # Equality of returned answers alone misses the extra allowed results.
        loose = self.edit("loose", LOOSE)
        identity = self.edit("identity", LOOSE + " (set exchange (body src))")
        self.assertIn("The guarantee permits every result.", self.author("prove", identity, "exchange"))
        example = {"input": {"src": [0, 0]}, "result": [0, 128]}
        result = self.proof(REVERSE, "exchange", loose, guarantee="expression",
                            guarantee_after="literal_true", reason="added", example=example)
        self.assertIn("draft", result)
        self.proof(loose, "exchange", REVERSE, reason="removed", example=example)
        self.proof(identity, "exchange", loose, reason="returned",
                   example={"input": {"src": [0, 128]}, "before": [0, 128], "after": [128, 0]})

        # Guarantees must be defined even for a result that the body never returns.
        partial = self.edit("partial", """(set exchange
          (contract (in (src (array u8 2))) (out (array u8 2)) (require true)
            (ensure (or (eq (at src 0) (at result 1)) (eq (at result 2) 0)))))""")
        self.proof(partial, "exchange", reason="post_fault", example=example)
        fault = self.edit("fault", LOOSE + " (set exchange (body (let ignored (at src (at src 0)) src)))")
        self.proof(fault, "exchange", reason="body_fault", example={"input": {"src": [128, 0]}})
        guarded = self.edit("guarded", LOOSE + """
            (set exchange (body (let i (at src 0) (if (le i 1) (put src i (at src i)) src))))""")
        self.author("prove", identity, "exchange", guarded)

    def test_projection_limit(self):
        large = self.edit("large", """
            (add (fn huge (export) (contract (in (src (array u8 1000))) (out u32)
                (require true) (ensure true)) (body (len src))))
            (add (fn dependent (export) (contract (in) (out u32) (require true) (ensure true))
                (body (call huge (fill u8 1000 1)))))""")
        self.proof(large, "huge", status="unknown", reason="projection")
        result = self.proof(large, "dependent", status="unknown", reason="helper", side="base")
        helper = result["helper"]
        self.assertTrue(helper["target"].startswith("@"))
        self.assertIn("snapshot", helper)
        self.fields(helper, label="huge", guarantee="literal_true", status="unknown",
                    reason="projection", projection=None)

    def test_option_record_and_pair(self):
        # The absent option has no meaningful payload. The second conjunct fails.
        sample = self.edit("sample", """
            (add (type packet (shape (record (value u8) (index u32)))))
            (add (fn sample (export)
                (contract (in (src (array u8 4)) (previous (option u8))) (out (pair (option $packet) (array u8 4)))
                  (require (and (match previous (none true) ((some n) false)) (eq (at src 3) 255)))
                  (ensure (and true (eq (at (second result) 1) 0))))
                (body (pair (some (make $packet (value 77) (index (u32 4294967295)))) (put src 1 98)))))""")
        self.proof(sample, "sample", example={
            "input": {"src": [0, 0, 0, 255], "previous": None},
            "returned": [{"some": {"value": 77, "index": 4294967295}}, [0, 98, 0, 255]],
            "condition": "(eq (at (second result) 1) 0)",
        })


if __name__ == "__main__":
    unittest.main()
