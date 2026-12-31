#!/usr/bin/env python3
"""Exercise replay in a private Accord build and store."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tempfile

from exercise import AUTHOR, DEMO, ROOT, Project, key, output, reject, run


def build(source, work):
    target = work / "target"
    compiler = Path(os.environ.get("APACE_AUTHOR_BUILD", AUTHOR.parent / ".build")) / "compiler"
    subprocess.run([ROOT / "compiler/process/build.py", compiler, target], check=True)
    compile_cmd = [source / "tools/compile.sh", target]
    subprocess.run([*compile_cmd, work / "accord"], check=True)
    os.environ["ACCORD"] = str(work / "accord/accord")
    p = Project(work)

    def round_trip(name, path):
        folder = work / name
        folder.mkdir()
        shutil.copyfile(path, folder / "source")
        expected = output(AUTHOR, "canon", path)
        snapshot = key(p.ac, "snapshot", p.store, folder, "--source", "source")
        assert output(p.ac, "program", p.store, snapshot) == expected
        copy = work / (name + "-copy")
        run(p.ac, "checkout", p.store, snapshot, copy)
        assert (copy / "source").read_bytes() == path.read_bytes()

    # Exercise the actual native compiler and Accord source, including all generated definitions.
    host = "macos" if platform.system() == "Darwin" else "linux"
    assembled = work / "compiler.apace"
    assembled.write_bytes(output(ROOT / "compiler/c/build.py", "assemble", host))
    round_trip("compiler", assembled)
    round_trip("author", ROOT / "apps/author/author.apace")
    full = work / "full.apace"
    full.write_bytes(output(*compile_cmd, "--source"))
    round_trip("native", full)
    print("Compiler C, author and Accord source round trips passed.")
    return p


def exercise(p, work):
    plans = ROOT / "verification/fixtures"
    ac, project, store = p.ac, p.project, p.store

    def save(contents, *flags):
        (p.tree / "planner.apace").write_bytes(contents)
        snapshot = key(ac, "snapshot", store, p.tree, "--source", "planner.apace", *flags)
        run(*p.checkpoint(snapshot, p.head()))
        return p.head()

    def prepare(parent, event):
        return [DEMO, "prepare", store, project, base, parent, task, p.author, event]

    def checkpoint(record):
        return [DEMO, "checkpoint", store, project, task, record]

    def replay(record):
        return [DEMO, "replay", store, record]

    def refusal(reason, command, data=b""):
        prior = p.head()
        reject(reason, *command, data=data)
        assert p.head() == prior

    def altered(field, new):
        revised = re.sub(rf"^{field} .*", f"{field} {new}", saved.decode(), flags=re.MULTILINE)
        path = work / "altered"
        path.write_text(revised)
        return key(ac, "put", store, path)

    source = (plans / "base.apace").read_bytes()
    base = save(source)
    original = p.resolve(base)
    start = work / "start"
    start.write_bytes(output(ac, "program", store, original))
    assert start.read_bytes() == source
    rev = output(AUTHOR, "focus", start, "plan_write").splitlines()[0].split()[1].decode()
    request = work / "request"
    request.write_text("Remove the redundant check.\n\n")
    task = key(AUTHOR, "issue", start, "--request", request, data=(
        f"(task remove_guard (base {rev}) (mode develop)\n"
        "  (write plan_write body) (preserve exports))\n"))
    change = (f"(change {rev} (task {task})\n"
              "  (set plan_write (body (call step size sent count))))\n").encode()
    event = key(ac, "id")
    refusal("outside", prepare(base, event),
            f"(change {rev} (task {task}) (set advance (label next_write)))\n")
    record = key(*prepare(base, event), data=change)
    assert record and p.head() == base

    # The helper precondition has changed. Restoring the same bytes changes the parent.
    other = save((plans / "b.apace").read_bytes())
    refusal("Stale parent", prepare(base, event), change)
    refusal("(0, 0, 1)", prepare(other, event), change)
    run(ac, "restore", store, project, base, "--parent", other, "--author", p.author, "--event", key(ac, "id"))
    restored = p.head()
    assert restored != base and p.resolve(restored) == original
    refusal("stale parent", checkpoint(record))
    saved = output(ac, "get", store, record)
    refusal("not an ancestor", replay(altered("base", restored)))

    # Neither an attachment nor whitespace changes may disappear in a rebase.
    (p.tree / "guide").write_bytes(b"guide\n")
    with_file = save(source, "--file", "guide")
    refusal("canonical planner.apace", prepare(with_file, event), change)
    with_layout = save(source.replace(b"\n", b"\r\n", 1))
    refusal("canonical planner.apace", prepare(with_layout, event), change)

    renamed = output(AUTHOR, "change", start, data=f"(change {rev} (set advance (label next_write)))\n")
    parent = save(renamed)
    event = key(ac, "id")
    record = key(*prepare(parent, event), data=change)
    assert p.head() == parent
    saved = output(ac, "get", store, record)
    lines = saved.decode().splitlines()
    for line in (f"base {base}", f"parent {parent}", f"event {event}", "established exact 8421376 8421376"):
        assert line in lines
    proposal = next(line[9:] for line in lines if line.startswith("proposal "))
    recovered = output(ac, "get", store, proposal)
    assert recovered == change
    # Replay must work without the original request, proposal or task files.
    grant = (p.tasks / task).rename(work / "grant")
    request.unlink()
    start.unlink()
    candidate = key(*replay(record))
    expected = (plans / "a.apace").read_bytes().replace(b"(label advance)", b"(label next_write)")
    assert output(ac, "program", store, candidate) == expected
    refusal("missing or changed", checkpoint(record))
    grant.rename(p.tasks / task)
    refusal("different project", [DEMO, "checkpoint", store, key(ac, "id"), task, record])
    for field in ("candidate", "checker", "apace-read"):
        refusal("did not reproduce", checkpoint(altered(field, original)))

    receipt = output(*checkpoint(record))
    revision = p.head()
    assert p.resolve(revision) == candidate
    assert output(ac, "receipt", store, project, event) == receipt
    assert f"(checkpoint {record})".encode() in output(ac, "get", store, revision)
    unchanged = run(*prepare(revision, key(ac, "id")), data=recovered)
    assert not unchanged.stdout and b"Unchanged" in unchanged.stderr and p.head() == revision

    # An intervening checkpoint cannot change an existing event's result.
    later = save(source)
    retry = json.loads(output(*checkpoint(record)))
    assert p.head() == later and retry["revision"] == revision and retry["head"] == later

    # Replay an intentional repair for all and only the exact fits.
    bad = ROOT / "verification/tests/changed.apace"
    base = save(bad.read_bytes())
    rev = output(AUTHOR, "focus", bad, "plan_write").splitlines()[0].split()[1].decode()
    task = key(AUTHOR, "issue", bad, data=f"""(task repair (base {rev}) (mode develop)
  (write plan_write contract body) (preserve exports)
  (replace plan_write (when (eq (sum sent count) size)) (expect (some size))))
""")
    record = key(*prepare(base, key(ac, "id")), data=f"""(change {rev} (task {task})
  (set plan_write
    (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
      (require (le sent size))
      (ensure (eq result
        (if (le (sum sent count) size) (some (add sent count)) none)))))
  (set plan_write (body (call step size sent count))))
""")
    assert b"established repair 32896 0 32896" in output(ac, "get", store, record).splitlines()
    fixed = key(*replay(record))
    assert output(ac, "program", store, fixed) == (plans / "a.apace").read_bytes()
    assert p.head() == base
    run(ac, "verify-history", store, project, "--full")
    print("Accord planner checkpoint and evidence replay passed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("accord_source", type=Path)
    args = parser.parse_args()
    if not os.access(args.accord_source / "tools/compile.sh", os.X_OK):
        parser.error("Pass the path of an Accord checkout.")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory(prefix="accord-test.") as directory:
        root = Path(directory).resolve()
        exercise(build(args.accord_source.resolve(), root), root)
        for script in ("refactor.py", "concurrent.py"):
            subprocess.run([DEMO.with_name(script)], check=True)
