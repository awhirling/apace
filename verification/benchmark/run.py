#!/usr/bin/env python3
"""Replay private edits through the public Apace authoring commands."""

import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import platform
import signal
import subprocess
import sys
import tempfile
from time import perf_counter_ns

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
AUTHOR = "apps/author/apace-author"
SOURCES = {
    "author": "apps/author/author.apace",
    "compact": "apps/author/compact.apace",
    "expand": "apps/author/expand.apace",
    "checker": "verification/scalar/checker.apace",
    "reverse": "docs/fixtures/reverse.apace",
    "impact": "verification/scalar/tests/impact.apace",
    "inspect": ["apps/inspect/build.sh", "--source"],
    "mac": ["compiler/macos/build.sh", "assemble", "--draft"],
}
LIMIT_NS = 100_000_000
REFUTATIONS = {"added", "removed", "gained", "lost", "returned", "ensure", "body_fault"}


def cases():
    lines = (HERE / "cases.txt").read_text().splitlines()
    edits = [line.split(maxsplit=3) for line in lines if line and not line.startswith("#")]
    if len(edits) != 100 or len({(p, name, part) for p, name, _, part in edits}) != 100:
        raise ValueError("Expected 100 distinct changes")
    if sum(expected == "accept" for _, _, expected, _ in edits) != 50:
        raise ValueError("Expected an even split of valid and invalid changes")
    if any(reason not in REFUTATIONS and reason != "accept" for _, _, reason, _ in edits):
        raise ValueError("Each edit must require a completed decision")
    return edits


def snapshot(contents):
    return "s" + hashlib.sha256(contents).hexdigest()


def prepare(program, work):
    source = SOURCES[program]
    contents = (ROOT / source).read_bytes() if isinstance(source, str) else subprocess.check_output(source)
    path = work / (program + ".apace")
    path.write_bytes(contents)
    return path, snapshot(contents)


def decision(report, code, name, base, draft):
    """A refuted root settles rejection even when callers remain unknown."""
    if report.get("status") == "unknown" and code == 1:
        return "unknown"
    if report["base"] != base or report["draft"] != draft:
        raise ValueError("Unexpected snapshots")
    rows = report["definitions"]
    counts = Counter(row["result"]["status"] for row in rows)
    statuses = ("established", "preserved", "refuted", "unknown")
    if set(counts).difference(statuses) or any(counts[k] != report[k] for k in statuses):
        raise ValueError("Inconsistent verdict counts")
    edited, = [row for row in rows if row["role"] == "edited"]
    if edited["label"] != name:
        raise ValueError("Unexpected edited definition")
    if code == 0 and not (counts["refuted"] or counts["unknown"]):
        return "accept"
    if code == 1:
        result = edited["result"]
        # A structured proof can encode new allowed results as a change in a
        # scalar probe's return value. Use the source-level reason and input.
        if (result["status"] == "refuted" and result.get("side") != "base"
                and result["reason"] in REFUTATIONS
                and isinstance(result["example"]["input"], (list, dict))):
            return result["reason"]
        if counts["unknown"]:
            return "unknown"
    raise ValueError("Inconsistent impact result")


def replay(number, edit, source, work):
    program, label, expected, part = edit
    path, base = source
    row = dict(case=number, program=program, label=label, expected=expected,
               base=base, source_bytes=path.stat().st_size, tool_calls=0)

    def call(command, *args, proposal=b""):
        row["tool_calls"] += 1
        start = perf_counter_ns()
        try:
            # The shell driver starts compilers and checkers. A timed-out
            # command must not leave them measuring work in the next case.
            pipe = subprocess.PIPE
            with subprocess.Popen([AUTHOR, command, *args], stdin=pipe, stdout=pipe,
                                  stderr=pipe, start_new_session=True) as process:
                try:
                    stdout, stderr = process.communicate(proposal, timeout=30)
                except (subprocess.TimeoutExpired, KeyboardInterrupt):
                    os.killpg(process.pid, signal.SIGKILL)
                    raise
        finally:
            row[command + "_ns"] = perf_counter_ns() - start
        if process.returncode and not (command == "impact" and process.returncode == 1):
            raise ValueError(stderr.decode(errors="replace").strip() or f"{command} failed")
        return stdout, process.returncode

    start = perf_counter_ns()
    try:
        context, _ = call("focus", path, label)
        row["focus_bytes"] = len(context)
        header = context.partition(b"(contract")[0]
        if not header.startswith(f"(focus {base}\n".encode()) or b"(export)" not in header:
            raise ValueError("Expected a private definition at the selected snapshot")
        proposal = f"(change {base} (set {label} {part}))\n".encode()
        row["proposal_bytes"] = len(proposal)
        candidate, _ = call("change", path, proposal=proposal)
        draft = work / "draft.apace"
        draft.write_bytes(candidate)
        response, code = call("impact", "--preserve", path, draft, "--json")
        row["report_bytes"] = len(response)
        row["draft"] = snapshot(candidate)
        row["draft_bytes"] = len(candidate)
        report = json.loads(response)
        row["definitions"] = len(report.get("definitions", []))
        row["checker"] = report.get("checker")
        name = part.split()[1][:-1] if part.startswith("(label ") else label
        row["actual"] = decision(report, code, name, base, row["draft"])
        if row["actual"] != expected:
            row["detail"] = report
    except (ValueError, KeyError, TypeError, AttributeError, subprocess.TimeoutExpired) as error:
        row.update(actual="error", detail=str(error))
    row["total_ns"] = perf_counter_ns() - start
    row["correct"] = row["actual"] == expected
    return row


def p95(values, total):
    # Missing values occupy the slowest ranks. Never drop a failed check
    # from the denominator, even if it returned instantly.
    rank = (95 * total + 99) // 100
    return sorted(values)[rank - 1] if len(values) >= rank else None


def summary(rows):
    correct = [r for r in rows if r["correct"]]
    return dict(
        cases=len(rows), correct=len(correct),
        incorrect_accepts=sum(r["actual"] == "accept" and r["expected"] != "accept" for r in rows),
        unresolved=sum(r["actual"] in ("unknown", "error") for r in rows),
        within_100_ms=sum(r["impact_ns"] <= LIMIT_NS for r in correct),
        impact_p95_ns=p95([r["impact_ns"] for r in correct], len(rows)),
        total_p95_ns=p95([r["total_ns"] for r in correct], len(rows)),
        focus_p95_bytes=p95([r["focus_bytes"] for r in rows if "focus_bytes" in r], len(rows)),
    )


def display(phase, rows, stats):
    def ms(value):
        return "incomplete" if value is None else f"{value / 1_000_000:.2f} ms"

    print(f"{phase}  {stats['correct']}/{len(rows)} correct, {stats['incorrect_accepts']} incorrect "
          f"acceptances, {stats['unresolved']} unresolved, {stats['within_100_ms']} within 100 ms")
    print(f"  p95  impact {ms(stats['impact_p95_ns'])}, full edit {ms(stats['total_p95_ns'])}, "
          f"focus {stats['focus_p95_bytes']} bytes", flush=True)
    for r in rows:
        if not r["correct"]:
            print(f"  #{r['case']} {r['program']} {r['label']} expected {r['expected']}, "
                  f"got {r['actual']} {r.get('detail', '')}", file=sys.stderr)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--json", action="store_true", help="write measurements for every case")
    parser.add_argument("--machine", default=platform.platform(), help="identify hardware and environment")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--smoke", action="store_true", help="run a short sample without scoring the target")
    mode.add_argument("--require-target", action="store_true", help="also fail below 95 warm checks in 100 ms")
    args = parser.parse_args()
    os.chdir(ROOT)
    os.environ["LC_ALL"] = "C"
    edits = list(enumerate(cases(), 1))
    if args.smoke:
        edits = [item for item in edits if item[0] in (1, 5, 40, 97, 99)]
    report = dict(machine=args.machine, smoke=args.smoke)
    if not args.json:
        print(args.machine, flush=True)
    with tempfile.TemporaryDirectory(prefix="apace-edits-") as directory:
        work = Path(directory)
        os.environ["APACE_TASK_DIR"] = str(work / "tasks")
        os.environ["TMPDIR"] = str(work)
        sources = {p: prepare(p, work) for p in sorted({edit[0] for _, edit in edits})}
        for phase in ("first", "warm"):
            rows = [replay(i, edit, sources[edit[0]], work) for i, edit in edits]
            if phase == "warm":
                for first, warm in zip(report["first"]["edits"], rows):
                    if any(first.get(k) != warm.get(k) for k in ("actual", "draft", "checker")):
                        warm["correct"] = False
                        # Keep the failing command's diagnostic when a pass
                        # stopped before producing a draft or verdict.
                        warm.setdefault("detail", "Decision, draft or checker changed between passes")
            stats = summary(rows)
            report[phase] = dict(summary=stats, edits=rows)
            if not args.json:
                display(phase, rows, stats)
    if not args.smoke:
        report["target_met"] = stats["within_100_ms"] >= 95
        if not args.json:
            print("Warm target met" if report["target_met"] else "Warm target missed")
    if args.json:
        json.dump(report, sys.stdout, indent=2)
        print()
    accurate = all(report[phase]["summary"]["correct"] == len(edits) for phase in ("first", "warm"))
    return 0 if accurate and (not args.require_target or report["target_met"]) else 1


if __name__ == "__main__":
    sys.exit(main())
