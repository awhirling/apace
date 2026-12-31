#!/usr/bin/env python3
"""Prepare and replay planner evidence. Only checkpoint can advance a project."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile


def arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="op", required=True)
    for name, args in {
        "prepare": "store project base parent task author event",
        "replay": "store record",
        "checkpoint": "store project task record",
    }.items():
        command = sub.add_parser(name)
        for arg in args.split():
            command.add_argument(arg)
    options = parser.parse_args()
    if not os.getenv("ACCORD"):
        parser.error("Set ACCORD to a built Accord command.")
    return options


def replay(args, work):
    app = Path(__file__).resolve().parents[2] / "apps/author"
    tools = Path(os.environ.get("APACE_AUTHOR_BUILD", app / ".build"))
    tasks = Path(os.environ.get("APACE_TASK_DIR", tools / "tasks"))
    for subdir in ("tasks", "scratch", "base", "parent", "new"):
        (work / subdir).mkdir()

    def accord(*argv):
        cmd = (os.environ["ACCORD"], *argv)
        result = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE)
        if result.returncode:
            raise SystemExit(1)
        return result.stdout

    def key(*argv):
        return accord(*argv).decode("ascii").rstrip("\n")

    def snapshot(store, folder):
        return key("snapshot", store, folder, "--source", "planner.apace")

    def recover(revision, folder):
        # Check the full snapshot, including layout and any extra files.
        selected = key("resolve", args.store, project, revision)
        (folder / "planner.apace").write_bytes(accord("program", args.store, selected))
        if selected != snapshot(work / "scratch", folder):
            raise SystemExit("Expected only a canonical planner.apace source.")
        return selected

    if args.op == "prepare":
        project, base, parent = args.project, args.base, args.parent
        task, author, event = args.task, args.author, args.event
    else:
        # Read only replay inputs. Reconstruct every byte of the record later.
        saved = accord("get", args.store, args.record)
        fields = {}
        for line in saved.decode("ascii").splitlines():
            name, _, value = line.partition(" ")
            if name in fields:
                raise SystemExit("Duplicate field in record.")
            fields[name] = value
        project, base, parent = fields["project"], fields["base"], fields["parent"]
        task, author, event = fields["task"], fields["author"], fields["event"]
        if args.op == "checkpoint" and (args.project, args.task) != (project, task):
            raise SystemExit("The record is for a different project or task.")

    for identifier in (project, author, event):
        if not re.fullmatch(r"@[0-9a-f]{32}", identifier):
            raise SystemExit("Expected an Accord ID.")
    if not re.fullmatch(r"t[0-9a-f]{64}", task):
        raise SystemExit("Expected an issued task version.")

    before = recover(base, work / "base")
    current = recover(parent, work / "parent")
    if base != parent:
        history = json.loads(accord("log", args.store, project))
        newest_first = [entry["revision"] for entry in history]
        if newest_first.index(base) < newest_first.index(parent):
            raise SystemExit("The task base is not an ancestor of this parent.")

    held = work / "tasks" / task
    change = work / "change"
    if args.op != "replay" and not (tasks / task).is_file():
        raise SystemExit("The issued task is missing or changed.")
    if args.op == "prepare":
        if parent != key("head", args.store, project):
            raise SystemExit("Stale parent. Prepare against the latest checkpoint.")
        shutil.copyfile(tasks / task, held)
        change.write_bytes(sys.stdin.buffer.read())
    else:
        held.write_bytes(accord("get", args.store, fields["assignment"]))
        change.write_bytes(accord("get", args.store, fields["proposal"]))
        if args.op == "checkpoint" and held.read_bytes() != (tasks / task).read_bytes():
            raise SystemExit("The issued task is missing or changed.")

    # Run the same copies of the author and checker whose keys go in the record.
    drivers = ("apace-author", "apace-read", "apace-tasks", "apace-diagnose",
               "tasks.awk", "diagnose.awk", "forms.awk", "declarations.awk")
    for name in drivers:
        shutil.copy(app / name, work)
    for worker in ("author", "check"):
        shutil.copy(tools / worker, work)
    env = dict(os.environ, APACE_AUTHOR_BUILD=str(work), APACE_TASK_DIR=str(work / "tasks"))
    parent_file = work / "parent/planner.apace"
    result = subprocess.run(
        [work / "apace-author", "rebase", work / "base/planner.apace", parent_file, task],
        env=env, capture_output=True, input=change.read_bytes(),
    )
    if result.returncode:
        sys.stderr.buffer.write(result.stderr)
        raise SystemExit(1)
    if result.stdout == parent_file.read_bytes():
        if args.op != "prepare":
            raise SystemExit("A replay record must describe an actual edit.")
        print("Unchanged. Nothing to checkpoint.", file=sys.stderr)
        return
    if not re.fullmatch(rb"established (exact [0-9]+|repair [0-9]+ [0-9]+) [0-9]+\n", result.stderr):
        raise SystemExit("Expected a completed planner comparison.")
    (work / "new/planner.apace").write_bytes(result.stdout)

    if args.op == "prepare":
        assignment = key("put", args.store, held)
        proposal = key("put", args.store, change)
        candidate = snapshot(args.store, work / "new")
    else:
        assignment = key("key", held)
        proposal = key("key", change)
        candidate = snapshot(work / "scratch", work / "new")
    if accord("program", args.store, candidate) != result.stdout:
        raise SystemExit("The saved program differs from the verified draft.")

    evidence = {
        "project": project, "base": base, "parent": parent,
        "task": task, "author": author, "event": event,
        "assignment": assignment, "proposal": proposal,
        "original": before, "current": current, "candidate": candidate,
        **{name: key("key", work / name) for name in drivers},
        "reader": key("key", work / "author"),
        "checker": key("key", work / "check"),
    }
    header = "apace-planner-checkpoint 2\n"
    record = (header + "".join(f"{k} {v}\n" for k, v in evidence.items())).encode("ascii") + result.stderr
    (work / "record").write_bytes(record)
    if args.op == "prepare":
        print(key("put", args.store, work / "record"))
    elif record != saved:
        raise SystemExit("The replay did not reproduce the record.")
    elif args.op == "replay":
        print(candidate)
    else:
        # Accord checks the parent under its lock and handles a retry of this event.
        sys.stdout.buffer.write(accord(
            "checkpoint", args.store, project, candidate, "--parent", parent,
            "--author", author, "--event", event, "--note", work / "record",
        ))


if __name__ == "__main__":
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    try:
        with tempfile.TemporaryDirectory(prefix="accord-planner.") as directory:
            replay(arguments(), Path(directory).resolve())
    except (OSError, ValueError, KeyError, TypeError) as error:
        raise SystemExit(f"Could not replay planner evidence. {error}")
