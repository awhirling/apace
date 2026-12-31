"""Measure three scripted authoring workflows from checkout through review."""

import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
from time import perf_counter_ns

import run

PROMPTS = {
    "digit": "In apps/author/author.apace, rewrite just the lower bound in digit as a "
             "strict comparison. Keep the upper bound and contract unchanged.",
    "space": "Copy verification/core.apace and verification/check.apace unchanged into "
             "one directory. In that split checker, express the tab and newline cases in "
             "space as one inclusive range. Preserve the other cases and all file boundaries.",
    "fits": "Assemble the inspector with apps/inspect/build.py --source. In fits, check "
            "size before offset. Preserve exact fits and avoid overflow on every input.",
}
INSTRUCTION = ("Use apace-author to inspect the original and propose a private draft. "
               "Compile the draft and verify preservation for all affected callers. "
               "Leave the checkout untouched and report your evidence.")

# The first inspector proposal deliberately overflows. Only a witnessed
# fault earns a second attempt. An unknown result or timeout fails.
PROPOSALS = {
    "digit": [("(and (gt ch 47) (le ch 57))", "accept")],
    "space": [("(or (or (eq ch 32) (eq ch 13)) (and (le 9 ch) (le ch 10)))", "accept")],
    "fits": [("(le (add offset size) used)", "body_fault"),
             ("(and (le size used) (le offset (sub used size)))", "accept")],
}


def review(base, draft, label, expression):
    """Canonical output has one ID-sorted record per line."""
    before, after = base.splitlines(), draft.splitlines()
    if len(before) != len(after):
        raise ValueError("A definition was added or removed")
    changes = [(a, b) for a, b in zip(before, after) if a != b]
    if len(changes) != 1:
        raise ValueError("Expected exactly one changed definition")
    old, new = changes[0]
    prefix, sep, body = new.partition(b" (body ")
    if (not sep or f" (label {label}) ".encode() not in prefix
            or old.partition(sep)[0] != prefix or body != (expression + "))").encode()):
        raise ValueError("The reviewed change differs from the requested body")


def workflow(label, work):
    row = dict(task=label, correct=False, context_bytes=0, attempts=[], calls=[])

    def call(command, *args, data=b""):
        argv = run.SOURCES["inspect"] if command == "assemble" else [run.AUTHOR, command, *args]
        record = dict(command=command)
        row["calls"].append(record)
        start = perf_counter_ns()
        try:
            output, error, code = run.invoke(argv, data)
            record["exit_code"] = code
        except subprocess.TimeoutExpired:
            record["failure"] = "timeout"
            raise
        except OSError:
            record["failure"] = "launch"
            raise
        finally:
            record["ns"] = perf_counter_ns() - start
        row["context_bytes"] += len(error)
        if command in ("focus", "impact", "check"):
            row["context_bytes"] += len(output)
        if code and not (command == "impact" and code == 1):
            raise ValueError(error.decode(errors="replace").strip() or f"{command} failed")
        return output, code

    start = perf_counter_ns()
    try:
        source = work / "original.apace"
        if label == "space":
            source = work / "checker"
            source.mkdir()
            for name in ("core.apace", "check.apace"):
                shutil.copyfile(run.ROOT / "verification" / name, source / name)
        elif label == "fits":
            source.write_bytes(call("assemble")[0])
        else:
            shutil.copyfile(run.ROOT / run.SOURCES["author"], source)
        originals = {p: p.read_bytes() for p in (source.iterdir() if source.is_dir() else [source])}

        focus, _ = call("focus", source, label, "--outline" if label == "digit" else "--body")
        header = focus.splitlines()[0].split()
        if len(header) != 2 or header[0] != b"(focus":
            raise ValueError("Expected a focus snapshot")
        handle = header[1].decode()
        if label == "digit":
            part, _ = call("focus", source, label, "--expression", "0.0")
            if b"0.0" not in focus or header[1] not in part or b"(le 48 ch)" not in part:
                raise ValueError("Unexpected lower bound in digit")
        elif label.encode() not in focus or b"(body" not in focus:
            raise ValueError("Expected the requested body")

        base = work / "base.apace"
        original, _ = call("canon", source)
        base.write_bytes(original)
        row.update(base=run.snapshot(original), focus_snapshot=handle, source_bytes=len(original))
        for expression, expected in PROPOSALS[label]:
            attempt = dict(expected=expected, compiled=None, actual="error")
            row["attempts"].append(attempt)
            draft = work / "draft.apace"
            if label == "digit":
                candidate, _ = call("replace", source, label, "0.0", handle, data=b"(gt ch 47)\n")
            else:
                proposal = f"(change {handle} (set {label} (body {expression})))\n".encode()
                if label == "space":
                    tree = work / "candidate"
                    call("change", source, "--out", tree, data=proposal)
                    if ({p.name for p in tree.iterdir()} != {"core.apace", "check.apace"}
                            or (tree / "check.apace").read_bytes() != originals[source / "check.apace"]):
                        raise ValueError("The split edit changed the companion file or layout")
                    candidate, _ = call("canon", tree)
                else:
                    candidate, _ = call("change", source, data=proposal)
            if any(p.read_bytes() != data for p, data in originals.items()):
                raise ValueError("The edit changed its original source")
            review(original, candidate, label, expression)
            draft.write_bytes(candidate)
            try:
                call("check", draft)
            except ValueError:
                attempt["compiled"] = False
                raise
            attempt["compiled"] = True
            response, code = call("impact", "--preserve", base, draft, "--json")
            attempt["draft"] = run.snapshot(candidate)
            attempt["actual"] = run.decision(json.loads(response), code, label, row["base"], attempt["draft"])
            if attempt["actual"] != expected:
                raise ValueError(f"Expected {expected}, got {attempt['actual']}")
        row["correct"] = True
    except (ValueError, KeyError, IndexError, OSError, TypeError, AttributeError, subprocess.TimeoutExpired) as error:
        row["detail"] = str(error)
    row["total_ns"] = perf_counter_ns() - start
    attempts = row["attempts"]
    row["first_attempt_compiled"] = attempts[0]["compiled"] if attempts else None
    row["first_attempt_preserved"] = (attempts[0]["actual"] == "accept"
                                      if attempts and attempts[0]["actual"] != "error" else None)
    row["retries"] = max(0, len(attempts) - 1)
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--machine", default=platform.platform())
    options = parser.add_mutually_exclusive_group()
    options.add_argument("--json", action="store_true")
    options.add_argument("--prompts", action="store_true", help="print the tasks for separate agent trials")
    args = parser.parse_args()
    if args.prompts:
        for name, prompt in PROMPTS.items():
            print(name, prompt, INSTRUCTION, sep="\n", end="\n\n")
        return 0
    os.chdir(run.ROOT)
    os.environ["LC_ALL"] = "C"
    rows = []
    with tempfile.TemporaryDirectory(prefix="apace-authoring-") as folder:
        os.environ["APACE_TASK_DIR"] = str(Path(folder) / "tasks")
        os.environ["TMPDIR"] = folder
        for name in PROMPTS:
            work = Path(folder) / name
            work.mkdir()
            rows.append(workflow(name, work))
    if args.json:
        json.dump(dict(mode="scripted", machine=args.machine, tasks=rows), sys.stdout, indent=2)
        print()
    else:
        print("Scripted workflows on", args.machine)
        for row in rows:
            outcomes = " → ".join(a["actual"] for a in row["attempts"])
            print(f"{row['task']:6} {row['context_bytes']:6} context bytes  {len(row['calls']):2} calls  "
                  f"{row['total_ns']/1e6:8.2f} ms  {outcomes} {row.get('detail', '')}".rstrip())
    return 0 if all(r["correct"] for r in rows) else 1


if __name__ == "__main__":
    sys.exit(main())
