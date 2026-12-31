"""Exercise scorekeeping without depending on host performance."""

from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import authoring
import run


class Benchmark(unittest.TestCase):
    def test_launch_failure_does_not_count_as_a_rejected_edit(self):
        for error, why in [(subprocess.TimeoutExpired("assemble", 30), "timeout"),
                           (FileNotFoundError("assemble"), "launch")]:
            with tempfile.TemporaryDirectory() as tmp, patch("run.invoke", side_effect=error):
                row = authoring.workflow("fits", Path(tmp))
            self.assertFalse(row["correct"])
            self.assertEqual(why, row["calls"][0]["failure"])
            self.assertIsNone(row["first_attempt_compiled"])
            self.assertIsNone(row["first_attempt_preserved"])

    def test_authoring_review_rejects_scope_creep(self):
        base = b"(apace 0)\n(fn @1 (label digit) (export) (body x))\n(fn @2 (label other) (body y))\n"
        draft = base.replace(b"body x", b"body z")
        authoring.review(base, draft, "digit", "z")
        for other in (base, draft + b"(fn @3)\n", draft.replace(b"@1", b"@3"),
                      draft.replace(b"body y", b"body x"), draft.replace(b"body z", b"body v")):
            with self.assertRaises(ValueError):
                authoring.review(base, other, "digit", "z")

    def test_recovery_requires_a_witness_then_a_valid_draft(self):
        def record(expr):
            return f"(apace 0)\n(fn @1 (label fits) (export) (body {expr}))\n".encode()

        base = record("true")
        bad = record("(le (add offset size) used)")
        good = record("(and (le size used) (le offset (sub used size)))")
        focus = b"(focus s0\n  (fn fits (body true)))\n"
        responses = [(out, b"", 0) for out in (base, focus, base, bad, b"", b"{}", good, b"", b"{}")]
        for first in ("unknown", "body_fault"):
            with tempfile.TemporaryDirectory() as tmp, patch("run.invoke", side_effect=responses), \
                    patch("run.decision", side_effect=[first, "accept"]):
                row = authoring.workflow("fits", Path(tmp))
            self.assertEqual(first == "body_fault", row["correct"])
            self.assertEqual(int(first == "body_fault"), row["retries"])
            self.assertTrue(row["first_attempt_compiled"])
            self.assertFalse(row["first_attempt_preserved"])
            self.assertEqual(len(focus) + 2 * len(row["attempts"]), row["context_bytes"])

    def test_corpus(self):
        edits = run.cases()
        self.assertEqual(set(run.SOURCES), {p for p, *_ in edits})
        self.assertEqual(100, len(edits))
        self.assertEqual(50, sum(reason == "accept" for _, _, reason, _ in edits))
        for _, _, reason, part in edits:
            self.assertIn(reason, ("accept", "added", "removed", "gained", "lost",
                                   "returned", "ensure", "body_fault"))
            self.assertEqual(part.count("("), part.count(")"))

    def test_rejection_needs_evidence_at_the_edited_definition(self):
        result = dict(status="refuted", reason="ensure", side="draft", example={"input": [48]})
        report = dict(base="before", draft="after", preserved=0, established=0,
                      refuted=1, unknown=1, definitions=[
                          dict(role="edited", label="digit", result=result),
                          dict(role="dependent", result=dict(status="unknown")),
                      ])
        self.assertEqual("ensure", run.decision(report, 1, "digit", "before", "after"))
        for code, name, base in ((0, "digit", "before"), (1, "other", "before"), (1, "digit", "stale")):
            with self.assertRaises(ValueError):
                run.decision(report, code, name, base, "after")
        result.update(reason="added", example={"input": {"src": [0, 0]}},
                      projection=dict(status="refuted", reason="returned"))
        self.assertEqual("added", run.decision(report, 1, "digit", "before", "after"))
        result["side"] = "base"
        self.assertEqual("unknown", run.decision(report, 1, "digit", "before", "after"))

    def test_renames_and_incomplete_coverage(self):
        row = dict(role="edited", label="decimal", result=dict(status="preserved"))
        report = dict(base="before", draft="after", preserved=1, established=0,
                      refuted=0, unknown=0, definitions=[row])
        self.assertEqual("accept", run.decision(report, 0, "decimal", "before", "after"))
        report["unknown"] = 1
        with self.assertRaises(ValueError):
            run.decision(report, 0, "decimal", "before", "after")
        self.assertEqual("unknown", run.decision({"status": "unknown"}, 1, "digit", "x", "y"))

    def test_incorrect_and_incomplete_checks_miss_the_target(self):
        good = dict(correct=True, expected="accept", actual="accept",
                    impact_ns=run.LIMIT_NS, total_ns=run.LIMIT_NS + 10, focus_bytes=100)
        pending = dict(good, correct=False, actual="unknown", impact_ns=1)
        rows = [good] * 95 + [pending] * 5
        self.assertEqual(95, run.summary(rows)["within_100_ms"])
        self.assertEqual(run.LIMIT_NS, run.summary(rows)["impact_p95_ns"])
        rows[0] = dict(good, impact_ns=run.LIMIT_NS + 1)
        self.assertEqual(94, run.summary(rows)["within_100_ms"])
        self.assertEqual(run.LIMIT_NS + 1, run.summary(rows)["impact_p95_ns"])
        rows[0] = dict(good, correct=False, expected="returned", impact_ns=1)
        stats = run.summary(rows)
        self.assertIsNone(stats["impact_p95_ns"])
        self.assertEqual((94, 1, 5), (stats["correct"], stats["incorrect_accepts"], stats["unresolved"]))

    def test_timeout_stops_only_the_current_command_group(self):
        with patch("run.subprocess.Popen") as launch, patch("run.os.killpg") as stop:
            command = launch.return_value.__enter__.return_value
            command.communicate.side_effect = run.subprocess.TimeoutExpired("focus", 30)
            source = (run.HERE / "cases.txt", "unused")
            row = run.replay(1, run.cases()[0], source, run.HERE)
            self.assertTrue(launch.call_args.kwargs["start_new_session"])
            stop.assert_called_once_with(command.pid, run.signal.SIGKILL)
            self.assertEqual("error", row["actual"])
            self.assertEqual(1, run.summary([row])["unresolved"])


if __name__ == "__main__":
    unittest.main()
