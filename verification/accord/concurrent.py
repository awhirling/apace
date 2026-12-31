#!/usr/bin/env python3
"""Two assignments at one revision. Only the reviewer saves a checkpoint."""
from pathlib import Path
import tempfile

from exercise import AUTHOR, ROOT, Project, key, output, reject, run


def exercise(work):
    p = Project(work)
    ac, tree, store = p.ac, p.tree, p.store
    program = work / "program"
    program.write_bytes(output(AUTHOR, "canon", ROOT / "verification/scalar/tests/impact.apace"))
    lines = program.read_bytes().splitlines(keepends=True)
    label = b"(label low_bits)"
    helper = lines[0] + b"".join(line for line in lines if label in line)
    (tree / "helper").write_bytes(helper.replace(b"(contract ", b"(contract    "))
    (tree / "callers").write_bytes(b"".join(line for line in lines if label not in line))
    (tree / "asset").write_bytes(b"fixture\0\xff")
    (tree / "asset").chmod(0o700)
    original = key(ac, "snapshot", store, tree, "--source", "helper", "--source", "callers", "--file", "asset")
    run(*p.checkpoint(original, "none"))
    revision = p.head()

    def at_base(action, *args):
        return [AUTHOR, action, "--project", store, p.project, revision, *args]

    focus = output(*at_base("focus", "low_bits"))
    base = focus.splitlines()[0].split()[1].decode()
    request = work / "request"
    request.write_text("Give the helper a shorter name.\n")
    rename = key(*at_base("issue", "--request", request), data=(
        f"(task rename (base {base}) (mode develop) (write low_bits label) (preserve exports))\n"))
    rewrite = key(*at_base("issue"), data=(
        f"(task rewrite (base {base}) (mode develop) (write low_bits body) (preserve exports))\n"))
    name = f"(change {base} (task {rename}) (set low_bits (label nibble)))\n"
    body = f"(change {base} (task {rewrite}) (set low_bits (body (rem n 16))))\n"
    keys = output(*at_base("rebase", rename), data=name)
    renamed = keys.splitlines()[2].decode()
    assert keys == f"{revision}\n{original}\n{renamed}\n".encode()
    assert p.head() == revision
    run(*p.checkpoint(renamed, revision))
    parent = p.head()
    assert parent != revision

    # The second author still sees the old label at the assigned revision.
    scoped = output(*at_base("focus", "low_bits", rewrite))
    assert output(AUTHOR, "focus", program, "low_bits", rewrite) == scoped
    proposal = output(*at_base("propose", rewrite), data=body)
    verified = output(*at_base("verify", rewrite), data=body)
    assert proposal == verified and label in verified
    report = output(*at_base("diff", "--task", rewrite, "--json"), data=body)
    assert b'"decision":"established"' in report

    # Failures cannot import even unreferenced objects.
    before = work / "before"
    before.write_bytes(output(ac, "verify-store", store, "--manifest"))
    reject("Conflict. This part changed", *at_base("rebase", rename), data=name.replace("nibble", "mask"))
    reject("outside", *at_base("rebase", rewrite), data=body.replace("(body (rem n 16))", "(label mask)"))
    reject("refuted", *at_base("rebase", rewrite), data=body.replace("rem n 16", "rem n 15"))
    malformed = p.probe(work, """if sys.argv[1] == 'resolve':
    print('base', 'parent', 'current', 'extra', sep=chr(10))
    sys.exit(0)""")
    reject("Expected the base snapshot", *at_base("focus", "low_bits"), env=malformed)
    wrong = p.probe(work, """if sys.argv[1] == 'apply-program':
    print(sys.argv[3])
    sys.exit(0)""")
    reject("differs from the verified result", *at_base("rebase", rewrite), data=body, env=wrong)
    run(ac, "verify-store", store, "--expect", before)
    assert p.head() == parent

    keys = output(*at_base("rebase", rewrite), data=body)
    candidate = keys.splitlines()[2].decode()
    assert keys == f"{parent}\n{renamed}\n{candidate}\n".encode()
    assert p.head() == parent
    review = work / "review"
    run(ac, "checkout", store, candidate, review)
    expected = (tree / "helper").read_bytes().replace(label, b"(label nibble)").replace(b"(band n 15)", b"(rem n 16)")
    assert (review / "helper").read_bytes() == expected
    for name in ("callers", "asset"):
        assert (review / name).read_bytes() == (tree / name).read_bytes()
    assert (review / "asset").stat().st_mode & 0o100
    run(*p.checkpoint(candidate, parent))
    assert p.resolve(p.head()) == candidate
    reject("stale parent", *p.checkpoint(renamed, parent))
    print("Two scoped tasks shared one Accord revision and preserved the newer label and source layout.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="accord-tasks.") as directory:
        exercise(Path(directory).resolve())
