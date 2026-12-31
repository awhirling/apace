"""Exercise scorekeeping without depending on host performance."""

import unittest
from unittest.mock import patch

import run


class Benchmark(unittest.TestCase):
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
