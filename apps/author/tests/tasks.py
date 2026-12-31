"""Exercise task scopes, repairs, comparison reports and incomplete checks."""

import json
import re

from support import AUTHOR, AuthorTest, BUG, PLANNER, PLANS, ROOT

CALLER = "@027378efb0544b6e8ab934f4ae56f098"
HELPER = "@5437a6b4c7da4297a4812cd11e503825"
GUARD = "(write plan_write body)"
STEP = "(write advance contract body)"
BOTH = f"(write {HELPER} body contract) {GUARD}"
A = "(set plan_write (body (use step advance) (call step size sent count)))"
B = """(set advance
     (contract (in (size u8) (sent u8) (count u8))
       (out (option u8)) (require (and (le sent size) (le count (sub size sent))))
       (ensure (eq result (some (add sent count))))))
   (set advance (body (some (add sent count))))"""
REPAIR = "(replace plan_write (when (eq (sum sent count) size)) (expect (some size)))"
EXTENSION = "(extend plan_write (when (gt sent size)) (expect none))"
CORRECT = """(set plan_write (contract (in (size u8) (sent u8) (count u8))
    (out (option u8)) (require (le sent size))
    (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))
    (set plan_write (body (call step size sent count)))"""
EXPANDED = """(set plan_write (contract (in (size u8) (sent u8) (count u8))
    (out (option u8)) (require true)
    (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))
    (set plan_write (body (if (gt sent size) none (call step size sent count))))"""
DECISION = "established repair 32896 0 32896"


def task(rev, grant):
    return f"(task simplify (base {rev}) (mode develop) {grant} (preserve exports))\n"


def proposal(rev, key, change):
    return f"(change {rev} (task {key})\n  {change})\n"


def fix_task(rev, cases):
    return (f"(task fix (base {rev}) (mode develop) (write plan_write contract body) "
            f"(preserve exports) {cases})\n")


def incorrect(condition):
    # The body and contract agree on the wrong answer at a single input.
    return f"""(set plan_write (contract (in (size u8) (sent u8) (count u8))
      (out (option u8)) (require (le sent size))
      (ensure (eq result (if {condition} none (if (le (sum sent count) size) (some (add sent count)) none))))))
      (set plan_write (body (if {condition} none (call step size sent count))))"""


def costly(expr):
    return "(not " * 200 + expr + ")" * 200


class Tasks(AuthorTest):
    def issue(self, src, spec, *args):
        return self.author("issue", src, *args, data=spec).strip()

    def test_whole_part_edits(self):
        rev = self.snapshot(PLANNER)
        for name, parts in [("a", A), ("b", B), ("ab", f"{B} {A}")]:
            draft = self.author("change", PLANNER, data=f"(change {rev} {parts})")
            self.assertEqual(draft, (PLANS / f"{name}.apace").read_text())
        # Reject the whole proposal even after one valid edit.
        self.reject("Duplicate or invalid", "change", PLANNER, data=f"(change {rev} {A} {A})")
        self.reject("Unknown definition", "change", PLANNER, data=f"(change {rev} {A} (set absent (body 0)))")

    def test_task_identity_and_scope(self):
        rev = self.snapshot(PLANNER)
        guard = self.issue(PLANNER, task(rev, GUARD))
        step = self.issue(PLANNER, task(rev, STEP))
        self.assertNotEqual(guard, step)
        self.assertEqual(step, self.issue(PLANNER, task(rev, f"(write {HELPER} body) (write advance contract)")))
        self.assertIn(f"(task simplify (base {rev}) (mode develop) (write {CALLER} body) (preserve exports exact))",
                      (self.tasks / guard).read_text().splitlines())
        view = self.author("focus", PLANNER, "plan_write", guard)
        self.assertIn(f"(task {guard} simplify)", view)
        self.assertIn(GUARD, view)
        self.assertIn("(preserve exports exact)", view)
        self.assertIn("(fn advance", view)
        self.assertEqual(view.count("(body"), 1)
        self.assertEqual(view.count("(write "), 1)
        both = self.issue(PLANNER, task(rev, BOTH))
        for key, parts, name in [(guard, A, "a"), (step, B, "b"), (both, f"{A} {B}", "ab")]:
            draft = self.author("propose", PLANNER, key, data=proposal(rev, key, parts))
            self.assertEqual(draft, (PLANS / f"{name}.apace").read_text())

        # A request is bound to this version but cannot add permissions.
        request = self.save("request", "Remove the redundant guard.\n(write advance body)\n")
        noted = self.issue(PLANNER, task(rev, GUARD), "--request", request)
        self.assertNotEqual(noted, guard)
        self.assertEqual((self.tasks / noted).read_bytes().split(b"\n", 1)[1], request.read_bytes())
        self.assertEqual(self.author("propose", PLANNER, noted, data=proposal(rev, noted, A)),
                         (PLANS / "a.apace").read_text())
        self.reject("outside", "propose", PLANNER, noted, data=proposal(rev, noted, "(set advance (body none))"))
        self.reject("mismatched task", "propose", PLANNER, noted, data=proposal(rev, guard, A))

    def test_rejected_changes(self):
        rev = self.snapshot(PLANNER)
        guard = self.issue(PLANNER, task(rev, GUARD))
        both = self.issue(PLANNER, task(rev, BOTH))
        step = self.issue(PLANNER, task(rev, STEP))
        args = ("propose", PLANNER, guard)
        error = self.reject("outside", *args, data=proposal(rev, guard, f"(set {HELPER} (label advance))"))
        self.assertIn("change:2:", error)
        for parts, reason in [
            (f"{A} {B}", "outside the issued task scope"),
            ("(set plan_write (export plan_write))", "outside"),
            ("(add (fn extra (export) (contract (in) (out bool) (require true) (ensure true)) (body true)))", "outside"),
            (f"{A} (set {CALLER} (body none))", "Duplicate"),
            ("(set plan_write (body (call missing)))", "Unknown definition"),
            ("(write advance body)", "Expected (change"),
            ("", "Expected (change"),
        ]:
            with self.subTest(parts=parts):
                self.reject(reason, *args, data=proposal(rev, guard, parts))
        change = proposal(rev, guard, A)
        self.reject("mismatched task", "propose", PLANNER, both, data=change)
        self.reject("mismatched task", *args, data=f"(change {rev} {A})")
        self.reject("Stale snapshot", *args, data=proposal("stale", guard, A))
        self.reject("Expected (apace", *args, data=change + "\0" + proposal(rev, step, B))
        stale = PLANS / "a.apace"
        self.reject("Stale snapshot", "propose", stale, guard, data=change)
        self.reject("Stale snapshot", "focus", stale, "plan_write", guard)
        self.reject("Stale snapshot", "issue", stale, data=task(rev, GUARD))

    def test_rejected_grants(self):
        rev = self.snapshot(PLANNER)
        valid = task(rev, GUARD)
        for spec, reason in [
            (task(rev, "(write absent body)"), "Unknown definition"),
            (task(rev, f"(write advance contract) (write {HELPER} contract)"), "Grant each"),
            (task(rev, "(write plan_write export)"), "Grant each"),
            (task(rev, "(write plan_write shape)"), "Grant each"),
            (valid.replace("develop", "strict"), "Develop"),
            (valid.replace("exports", "exports contract"), "exact"),
            (valid.replace(" (preserve exports)", ""), "Expected a task"),
            (valid.rstrip() + " (write advance body)\n", "Expected a task"),
        ]:
            with self.subTest(spec=spec):
                self.reject(reason, "issue", PLANNER, data=spec)

    def test_ambiguous_grant(self):
        rev = self.snapshot(PLANNER)
        key = self.issue(PLANNER, task(rev, "(write advance label body)"))
        parts = "(set advance (label plan_write)) (set advance (body none))"
        changed = self.author("propose", PLANNER, key, data=proposal(rev, key, parts))
        self.assertIn(f"(fn {HELPER} (label plan_write)", changed)
        self.assertIn("(body none)", changed)
        ambiguous = self.save("ambiguous", changed)
        rev = self.snapshot(ambiguous)
        self.reject("Ambiguous label", "issue", ambiguous, data=task(rev, GUARD))
        by_id = self.issue(ambiguous, task(rev, f"(write {HELPER} body)"))
        self.assertIn(f"(write {HELPER} body)", self.author("focus", ambiguous, HELPER, by_id))
        self.reject("outside", "propose", ambiguous, by_id, data=proposal(rev, by_id, f"(set {CALLER} (body none))"))

    def test_corrupt_record(self):
        rev = self.snapshot(PLANNER)
        guard = self.issue(PLANNER, task(rev, GUARD))
        both = self.issue(PLANNER, task(rev, BOTH))
        record = self.tasks / guard
        record.write_bytes((self.tasks / both).read_bytes())
        self.reject("stored task has changed", "propose", PLANNER, guard, data=proposal(rev, guard, B))
        self.reject("Cannot store", "issue", PLANNER, data=task(rev, GUARD))
        record.unlink()
        self.reject("Unknown task", "focus", PLANNER, "plan_write", guard)
        self.assertEqual(self.snapshot(PLANNER), rev)

    def test_invalid_task_lookup(self):
        key = "t" + "a" * 64
        (self.tasks / key).mkdir(parents=True)
        self.reject("Unknown task version", "focus", PLANNER, "plan_write", key)
        self.reject("Unknown task version", "focus", PLANNER, "plan_write", "t" + "a" * 8190)

    def test_task_verification(self):
        rev = self.snapshot(PLANNER)
        guard = self.issue(PLANNER, task(rev, GUARD))
        both = self.issue(PLANNER, task(rev, BOTH))
        result = self.invoke(AUTHOR, "verify", PLANNER, guard, data=proposal(rev, guard, A))
        self.assertEqual(result.stdout, (PLANS / "a.apace").read_bytes())
        self.assertIn(b"established exact 8421376 8421376", result.stderr.splitlines())
        self.reject("refuted call_require", "verify", PLANNER, both, data=proposal(rev, both, f"{A} {B}"))

    def test_repair_cases(self):
        rev = self.snapshot(BUG)
        fix = self.issue(BUG, fix_task(rev, REPAIR))
        self.assertIn(REPAIR.replace("plan_write", CALLER), (self.tasks / fix).read_text())
        self.assertIn(REPAIR, self.author("focus", BUG, "plan_write", fix))
        expensive = costly("(eq (sum sent count) size)")
        for cases, reason in [
            (f"{REPAIR} {REPAIR}", "Two cases"),
            ("(replace plan_write (when false) (expect none))", "no inputs"),
            ("(extend plan_write (when true) (expect none))", "Use replace"),
            ("(replace advance (when true) (expect none))", "exported"),
            ("(replace plan_write (when true))", "when and expect"),
            ("(replace plan_write (when true) (expect result))", "invalid expression"),
            ("(replace plan_write (when (gt count (sub size sent))) (expect none))", "failed on input (0, 1, 0)"),
            (f"(replace plan_write (when {expensive}) (expect (some size)))", "unknown check_limit"),
        ]:
            with self.subTest(reason=reason):
                self.reject(reason, "issue", BUG, data=fix_task(rev, cases))
        self.reject("already holds", "issue", PLANNER, data=fix_task(self.snapshot(PLANNER), REPAIR))

    def test_repair_decisions(self):
        rev = self.snapshot(BUG)
        fix = self.issue(BUG, fix_task(rev, REPAIR))
        args = ("verify", BUG, fix)
        partial = proposal(rev, fix, incorrect("(and (eq size 6) (and (eq sent 6) (eq count 0)))"))
        self.author("propose", BUG, fix, data=partial)
        self.reject("input (6, 6, 0), expected some(6) but got none", *args, data=partial)
        extra = incorrect("(and (eq size 6) (and (eq sent 3) (eq count 2)))")
        self.reject("refuted result 6 3 2", *args, data=proposal(rev, fix, extra))
        correct = proposal(rev, fix, CORRECT)
        result = self.invoke(AUTHOR, *args, data=correct)
        self.assertEqual(result.stdout, (PLANS / "a.apace").read_bytes())
        self.assertIn(DECISION, result.stderr.decode().splitlines())

        # Input positions in the task survive a swap of argument names.
        swapped = correct.replace("size", "temp").replace("count", "size").replace("temp", "count")
        result = self.invoke(AUTHOR, *args, data=swapped)
        self.assertIn(b"(in (count u8) (sent u8) (size u8))", result.stdout)
        self.assertIn(DECISION, result.stderr.decode().splitlines())
        self.reject("outside", *args, data=proposal(rev, fix, f"{CORRECT} (set advance (body none))"))
        self.reject("Stale snapshot", "verify", PLANNER, fix, data=correct)
        self.reject("Expected (change", *args, data=proposal(rev, fix, f"{CORRECT} {EXTENSION}"))
        request = self.save("request", REPAIR + "\n")
        plain = self.issue(BUG, fix_task(rev, ""), "--request", request)
        self.reject("refuted result", "verify", BUG, plain, data=proposal(rev, plain, CORRECT))
        self.reject("mismatched task", *args, data=proposal(rev, plain, CORRECT))

        combined = self.issue(BUG, fix_task(rev, f"{REPAIR} {EXTENSION}"))
        self.assertNotEqual(fix, combined)
        self.reject("refuted domain", "verify", BUG, combined, data=proposal(rev, combined, CORRECT))
        result = self.invoke(AUTHOR, "verify", BUG, combined, data=proposal(rev, combined, EXPANDED))
        self.assertEqual(result.stdout, (PLANS / "extended.apace").read_bytes())
        self.assertIn(b"established repair 32896 8355840 8388736", result.stderr.splitlines())

    def test_repair_comparisons(self):
        rev = self.snapshot(BUG)
        fix = self.issue(BUG, fix_task(rev, REPAIR))
        correct = proposal(rev, fix, CORRECT)
        verified = self.save("verified", self.author("verify", BUG, fix, data=correct))
        text = self.author("diff", BUG, verified)
        self.assertIn("32,896 inputs (sent + count = size)", text)
        self.assertIn("none -> some(size)", text)
        self.assertIn("8,388,480 admitted inputs are unchanged.", text)
        raw = self.author("diff", BUG, "-", "--json", data=verified.read_bytes())
        self.assertEqual(raw, self.author("diff", "-", verified, "--json", data=BUG.read_bytes()))
        report = json.loads(raw)
        self.assertEqual(report["base"], rev)
        self.assertEqual(report["draft"], self.snapshot(verified))
        returned = report["findings"]["returned"]
        self.assertEqual(returned["coverage"], "complete")
        self.assertEqual(returned["inputs"], 32896)
        self.assertEqual(returned["when"], "sent + count = size")

        args = ("diff", BUG, "--task", fix, "--json")
        scoped = json.loads(self.author(*args, data=correct))
        self.assertEqual(scoped["task"], fix)
        self.assertEqual(scoped["decision"], DECISION)
        self.assertNotEqual(scoped["report"], report["report"])
        partial = proposal(rev, fix, incorrect("(and (eq size 6) (and (eq sent 6) (eq count 0)))"))
        scoped = json.loads(self.author(*args, data=partial, status=1))
        self.assertTrue(scoped["decision"].startswith("refuted expected 6 6 0 "))
        returned = scoped["findings"]["returned"]
        self.assertEqual(returned["coverage"], "complete")
        self.assertEqual(returned["inputs"], 32895)
        self.assertIsNone(returned["when"])
        self.reject("outside", "diff", BUG, "--task", fix, data=proposal(rev, fix, f"{CORRECT} (set advance (body none))"))
        self.reject("Stale snapshot", "diff", PLANNER, "--task", fix, data=correct)

    def test_changed_guarantees(self):
        weaker = ROOT / "verification/tests/weaker.apace"
        findings = json.loads(self.author("diff", PLANNER, weaker, "--json"))["findings"]
        added = findings["added"]
        self.assertEqual(added["coverage"], "complete")
        self.assertEqual(added["inputs"], 8421376)
        self.assertEqual(added["pairs"], 2155872256)
        self.assertEqual(added["example"]["before"], "some(0)")
        self.assertEqual(added["example"]["after"], "some(0)")
        self.assertEqual(added["example"]["result"], "none")
        self.assertEqual(findings["returned"], {"coverage": "complete", "inputs": 0})

        # 256 extra choices per triple exceed a 32-bit pair count.
        extended = PLANS / "extended.apace"
        allowed = re.sub(r"\(ensure \(eq result .* \(body ", "(ensure true)) (body ", extended.read_text(), count=1)
        report = json.loads(self.author("diff", extended, self.save("any", allowed), "--json"))
        added = report["findings"]["added"]
        self.assertEqual(added["coverage"], "complete")
        self.assertEqual(added["inputs"], 16777216)
        self.assertEqual(added["pairs"], 4294967296)

        report = json.loads(self.author("diff", PLANNER, PLANS / "b.apace", "--json"))
        self.assertEqual(report["changed"], 0)
        self.assertEqual(report["affected_callers"], [{"id": CALLER, "before": "plan_write", "after": "plan_write"}])
        report = json.loads(self.author("diff", PLANNER, PLANS / "ab.apace", "--json", status=1))
        self.assertEqual(report["coverage"], "unknown")
        self.assertTrue(report["diagnostic"].startswith("refuted call_require 0 0 1 "))
        self.assertNotIn("findings", report)

    def test_incomplete_comparisons(self):
        padding = b" " * 50000
        report = json.loads(self.author("diff", PLANNER, "-", "--json", status=1, data=padding))
        self.assertEqual(report["coverage"], "unknown")
        self.assertEqual(report["diagnostic"], "unknown input_limit 32767")
        # Scoped comparisons still need both outcomes for oversized programs.
        padded = self.save("padded", PLANNER.read_bytes() + padding)
        rev = self.snapshot(padded)
        key = self.issue(padded, task(rev, GUARD))
        change = proposal(rev, key, A)
        report = json.loads(self.author("diff", padded, "--task", key, "--json", data=change, status=1))
        self.assertEqual(report["decision"], "unknown input_limit 32768")
        self.assertEqual(report["diagnostic"], "unknown input_limit 32767")
        self.reject("unknown input_limit", "verify", padded, key, data=change)
        expensive = self.save("costly", BUG.read_text().replace("(le sent size)", costly("(le sent size)"), 1))
        report = json.loads(self.author("diff", PLANNER, expensive, "--json", status=1))
        self.assertEqual(report["findings"]["gained"], {"coverage": "unknown", "witnessed_inputs": 0})
        self.assertEqual(report["findings"]["returned"]["coverage"], "partial")
        self.assertIn("witnessed_inputs", report["findings"]["returned"])
        self.assertNotIn("changed", report)
