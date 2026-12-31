#!/usr/bin/env python3
"""Check the same refactor on local files and on Accord snapshots."""
from pathlib import Path
import shutil
import tempfile

from exercise import AUTHOR, ROOT, Project, key, output, reject, run


def exercise(work):
    p = Project(work)
    ac, tree, store = p.ac, p.tree, p.store
    code, asset = tree / "code", tree / "asset"

    def snapshot(folder):
        return key(ac, "snapshot", store, folder, "--source", "code", "--file", "asset")

    def program(name, snapshot):
        path = work / name
        path.write_bytes(output(ac, "program", store, snapshot))
        return path

    shutil.copyfile(ROOT / "verification/scalar/tests/impact.apace", code)
    asset.write_bytes(b"base\0")
    original = snapshot(tree)
    run(*p.checkpoint(original, "none"))
    first = p.head()
    source = program("original", original)
    focus = output(AUTHOR, "focus", source, "low_bits")
    base = focus.splitlines()[0].split()[1].decode()

    def edit(change):
        code.write_bytes(output(AUTHOR, "change", source, data=f"(change {base} {change})\n"))
        return snapshot(tree)

    rename = "(set low_bits (label nibble))"
    rewrite = "(set low_bits (body (rem n 16)))"
    proposed = edit(rewrite)
    inline = edit("(set selected (body (gt (band n 15) 0)))")
    asset.write_bytes(b"later\0\xff")
    asset.chmod(0o700)
    renamed = edit(rename)
    run(*p.checkpoint(renamed, first))
    parent = p.head()
    current = p.resolve(parent)
    head = program("current", current)
    draft = program("draft", proposed)
    review = work / "candidate"
    run(ac, "checkout", store, current, review)
    result = run(AUTHOR, "reconcile", source, head, draft)
    assert b"Combined draft.  4 established" in result.stderr
    merged = review / "code"
    merged.write_bytes(result.stdout)
    expected = edit(f"{rename} {rewrite}")
    assert snapshot(review) == expected and p.head() == parent

    # The issued task checks the same canonical bytes via either route.
    at_base = ["--accord", store, original]
    assert output(AUTHOR, "focus", *at_base, "low_bits") == focus
    task = key(AUTHOR, "issue", *at_base, data=(
        f"(task rewrite (base {base}) (mode develop) (write low_bits body) (preserve exports))\n"))
    change = f"(change {base} (task {task}) {rewrite})\n"
    assert output(AUTHOR, "verify", *at_base, task, data=change) == draft.read_bytes()
    report = output(AUTHOR, "diff", *at_base, "--task", task, "--json", data=change)
    assert b'"decision":"established"' in report
    assert output(AUTHOR, "rebase", *at_base, current, task, data=change) == result.stdout
    impact = output(AUTHOR, "impact", "--preserve", *at_base, proposed, "--json")
    assert b'"preserved":3,"established":1' in impact
    assert p.head() == parent

    # Resolve both snapshots in one pass, leaving stdin for the proposal.
    project = ["--project", store, p.project, first]
    applied = output(AUTHOR, "reconcile", *project, "-", data=draft.read_bytes())
    assert applied == f"{parent}\n{current}\n{expected}\n".encode() and p.head() == parent
    wider = edit(f"{rename} (set low_bits (body (band n 31)))")
    run(*p.checkpoint(wider, parent))
    latest = p.head()
    reject("stale parent", *p.checkpoint(expected, parent))
    later = program("later", p.resolve(latest))
    inlined = program("inline", inline)
    failure = run(AUTHOR, "reconcile", source, later, inlined, status=1)
    example = "Example  (16, true)  true -> false"
    assert not failure.stdout and b"Original proposal.  2 established" in failure.stderr
    assert example.encode() in failure.stderr and p.head() == latest
    print("Accord preserved the newer attachment and rejected a stale save and an unsafe refactor.")

    # A helper move, extra spaces and a binary executable survive reconciliation.
    split = work / "project with spaces"
    split.mkdir()
    lines = head.read_bytes().splitlines(keepends=True)
    label = b"(label nibble)"
    helper = split / "helper"
    helper.write_bytes(lines[0] + b"".join(
        line.replace(label, b"(label   nibble)") for line in lines if label in line))
    (split / "callers").write_bytes(b"".join(line for line in lines if label not in line))
    shutil.copy(asset, split)
    split_cmd = [ac, "snapshot", store, split, "--source", "helper", "--source", "callers", "--file", "asset"]
    moved = key(*split_cmd)
    helper.write_bytes(helper.read_bytes().replace(b"(band n 15)", b"(rem n 16)"))
    intended = key(*split_cmd)
    assert moved != intended
    check = run(AUTHOR, "reconcile", *at_base, moved, "-", data=draft.read_bytes())
    assert check.stdout == f"{intended}\n".encode()
    assert b"Original proposal." in check.stderr and b"Combined draft." in check.stderr
    assert output(ac, "program", store, intended) == merged.read_bytes()
    assert key(AUTHOR, "reconcile", *at_base, current, draft) == expected
    reject(example, AUTHOR, "reconcile", *at_base, wider, inlined)
    assert p.head() == latest
    print("Accord reconciliation kept the newer file layout and left the head alone.")

    def compare(command, local, remote, status=0, env=None):
        direct = output(AUTHOR, command, *local, status=status)
        assert output(AUTHOR, command, *remote, status=status, env=env) == direct

    now = ["--project", store, p.project, latest]
    compare("scalar", [source, "low_bits", "--json"], [*at_base, "low_bits", "--json"])
    compare("scalar", [source, "--all"], [*at_base, "--all"])
    compare("scalar", [source, "low_bits", draft], [*at_base, "low_bits", proposed])
    compare("impact", [head, merged, "--json"], ["--accord", store, moved, intended, "--json"])
    for remote in ([*at_base, wider], project):
        compare("impact", [source, later], remote, status=1)
    for remote in ([*at_base, "low_bits", wider], [*project, "low_bits"]):
        compare("scalar", [source, "low_bits", later, "--json"], [*remote, "--json"], status=1)
    compare("scalar", [later, "nibble", later], [*now, "nibble"])
    compare("impact", [later, later, "--json"], [*now, "--json"])

    # An unchanged candidate still needs independent recovery after apply-program.
    probe = p.probe(work, """if sys.argv[1] == 'program':
    with open(os.environ['calls'], 'ab') as calls:
        calls.write(b'x')""")
    calls = work / "reads"
    probe["calls"] = str(calls)
    compare("impact", [later, later, "--json"], [*now, "--json"], env=probe)
    assert calls.read_bytes() == b"x"
    calls.unlink()
    assert key(AUTHOR, "reconcile", *at_base, original, source, env=probe) == original
    assert calls.read_bytes() == b"xx"

    reject(example, AUTHOR, "reconcile", *project, inlined)
    reject("", AUTHOR, "reconcile", "--project", store, p.project, original, draft)
    reject("", AUTHOR, "impact", "--project", store, p.author, first)
    reject("", AUTHOR, "impact", *project, "--other")
    reject("", AUTHOR, "scalar", *project, "--all")
    reject("", AUTHOR, "scalar", *project)
    reject("", AUTHOR, "scalar", *at_base, "--all", wider)
    reject("", AUTHOR, "scalar", "--accord", store, latest, "nibble")
    reject("", AUTHOR, "impact", "--accord", store, moved, "invalid")
    reject("", AUTHOR, "impact", "--accord", store, moved, intended, "--other")
    reject("", AUTHOR, "reconcile", *at_base, current)
    assert p.head() == latest
    print("Stored programs and local files gave the same scalar and impact reports.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="accord-refactor.") as directory:
        exercise(Path(directory).resolve())
