#!/usr/bin/env python3
"""Exercise a relocated installation with no access to the test runner's workers."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "apps/build.py"


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def run(*args, data=b"", status=0):
    result = subprocess.run(args, input=data, capture_output=True)
    require(result.returncode == status,
            f"{args} returned {result.returncode}, expected {status}\n"
            f"{result.stderr.decode(errors='replace')}\n{result.stdout[:500]!r}")
    return result


def author(*args, **kwargs):
    return run("apace-author", *args, **kwargs).stdout


def install(compiler, work):
    # An existing directory and a failed compilation must both survive safely.
    Path("my project").mkdir()
    existing = subprocess.run([BUILD, compiler, "my project"], capture_output=True)
    require(existing.returncode and Path("my project").is_dir(), "Reused an existing directory")

    # Use our own probe. macOS may refuse to launch a relocated system binary.
    probe = work / "failing-compiler"
    probe.write_text("""#!/usr/bin/env python3
from pathlib import Path
import sys
Path(__file__).with_name("attempt").write_text(sys.argv[0])
sys.exit(1)
""")
    probe.chmod(0o700)
    failed = subprocess.run([BUILD, probe, "broken"], capture_output=True)
    require(failed.returncode and not Path("broken").exists(), "Published an incomplete kit")
    require(Path("attempt").read_text() == str(probe), "Ran the wrong compiler")
    require(b"Could not compile the authoring tool." in failed.stderr, failed.stderr)

    output = run(BUILD, compiler, "original").stdout
    require(output.rstrip(b"\n") == os.fsencode(work / "original"), output)
    kit = (work / "original").rename(work / "moved tools")
    os.environ["PATH"] = str(kit / "bin") + os.pathsep + os.environ["PATH"]
    for path in kit.rglob("*"):
        if path.is_file() and os.access(path, os.X_OK):
            with path.open("rb") as program:
                require(program.read(4) in (b"\x7fELF", b"\xcf\xfa\xed\xfe"),
                        f"Unexpected non-native executable in the installation: {path}")
    for command in ("apace-author", "apace-process", "apace-inspect", "apace-apx"):
        executable = kit / "bin" / command
        require(shutil.which(command) == str(executable), f"Missing {executable}")
    require((kit / "lib/process/c").read_bytes() == compiler.read_bytes(),
            "Kit and input compilers differ")
    return kit


def cli_helpers():
    draft = (ROOT / "apps/cli-test.draft").read_bytes() + b"\n" + (ROOT / "apps/cli.draft").read_bytes()
    Path("cli.draft").write_bytes(draft)
    program = run("apace-process", "--init", "cli.draft").stdout
    run("apace-process", "--canonical", "-", "test cli", data=program)
    directory = Path("relative tmp")
    directory.mkdir()
    result = subprocess.run(["./test cli"], capture_output=True, env=dict(os.environ, TMPDIR=str(directory)))
    require(result.returncode == 0 and not result.stdout and not result.stderr, "CLI helper test failed")
    require(not list(directory.iterdir()), "Leaked temporary files")


def programs(kit):
    reverse = Path("reverse").read_bytes()
    author("check", "reverse")
    Path("split").mkdir()
    lines = reverse.splitlines(keepends=True)
    Path("split/left.apace").write_bytes(b"".join(lines[:2]))
    Path("split/right.apace").write_bytes(lines[-1])
    base = author("focus", "split", "exchange", "--outline").split()[1]
    author("replace", "split", "exchange", "0.2", base, "--out", "fresh tree", data=b"(at src 0)\n")
    require(author("canon", "fresh tree") == reverse, "Split project changed")

    author("prove", "reverse", "reverse_input")
    Path("linked").write_bytes(author("package", ROOT / "apps/package/example",
                                      "+std_bounds", "+std_sequence", "+std_binary"))
    author("prove", "linked", "encode_u32_le")
    author("build", "linked", "reader")
    require(run("./reader", data=b"xy\0z").stdout == b"\2\0\0\0", "Wrong package output")
    author("build", "reverse", "stream program")
    require(run("./stream program", data=b"ab").stdout == b"ba", "Wrong stream output")

    # The stream compiler in the moved installation must support C's borrowed views.
    author("build", ROOT / "compiler/c/tests/views.apace", "views")
    require(run("./views", data=b"123456789abc").stdout == b"6g\x004", "Wrong view output")
    Path("show.apace").write_bytes(run("apace-process", "--init", "show.draft").stdout)
    # Checking a process needs no linker input.
    host = kit / "lib/process/lib/host.o"
    host.rename("host.o")
    run("apace-process", "--check", "show.apace")
    Path("host.o").rename(host)
    run("apace-process", "show.apace", "show")
    require(run("./show", "reverse").stdout == reverse, "Wrong process output")
    Path("layout").write_bytes(author("init", ROOT / "apps/author/tests/layout.draft"))
    author("check", "layout")
    vector = ROOT / "compiler/c/collections/reverse.draft"
    Path("vector.apace").write_bytes(run("apace-process", "--init", vector).stdout)
    run("apace-process", "--heap-bytes", "15872", "vector.apace", "reverse argument")
    require(run("./reverse argument", "hello").stdout == b"olleh", "Wrong vector output")

    require(run("apace-inspect", "show").stdout.startswith((b"Mach-O", b"ELF")),
            "Unrecognized native image")
    run("apace-apx", "reverse", "image")
    run("apace-apx", "--check", "reverse", "image")
    require(run("apace-inspect", "image").stdout.startswith(b"APX 0"), "Unrecognized APX image")


def mask_task(revision):
    return (b"(task mask (base " + revision +
            b") (mode develop) (write low_bits body) (preserve exports))\n")


def mask_change(revision, task=None):
    grant = b" (task " + task + b")" if task else b""
    return b"(change " + revision + grant + b" (set low_bits (body (rem n 16))))\n"


def scalar():
    require(b"256 admitted inputs" in author("scalar", "helpers", "low_bits"),
            "Incomplete scalar check")
    require(b"5 established, 0 refuted, 0 unknown" in author("scalar", "helpers", "--all"),
            "Incomplete batch check")
    revision = author("focus", "helpers", "low_bits").split()[1]
    draft = author("change", "helpers", data=mask_change(revision))
    Path("draft").write_bytes(draft)
    require(author("reconcile", "helpers", "helpers", "draft") == draft,
            "Reconciliation changed the draft")
    task = author("issue", "helpers", data=mask_task(revision)).strip()
    require(author("verify", "helpers", task, data=mask_change(revision, task)) == draft,
            "Verification changed the draft")

    for name in ("mask", "equivalent"):
        Path(name).write_bytes(run(ROOT / "verification/scalar/tests/callers.py", "4", name).stdout)
    report = json.loads(author("impact", "--preserve", "mask", "equivalent", "--json"))
    require([report[k] for k in ("preserved", "established", "refuted", "unknown")] == [3, 1, 0, 0],
            report)


def process_limits():
    # A scalar helper uses its program's target. An import change cannot switch
    # compilation limits during a comparison.
    reserve = (ROOT / "compiler/process/linux/tests/reserve.apace").read_bytes()
    helper, = (line for line in author("canon", "helpers").splitlines(True)
               if b"(label low_bits)" in line)
    Path("large-process").write_bytes(Path("show.apace").read_bytes() + helper +
                                      reserve.replace(b"268423120", b"150000000"))
    run("apace-process", "--check", "large-process")
    require(b"256 admitted inputs" in author("scalar", "large-process", "low_bits"),
            "Process helper could not be checked")
    revision = author("focus", "large-process", "low_bits").split()[1]
    draft = author("change", "large-process", data=mask_change(revision))
    Path("large-draft").write_bytes(draft)
    report = json.loads(author("impact", "large-process", "large-draft", "--json"))
    require([report[k] for k in ("established", "refuted", "unknown")] == [1, 0, 0], report)
    rejected = json.loads(author("impact", "--preserve", "large-process", "large-draft",
                                 "--json", status=1))
    require(rejected["reason"] == "process", rejected)
    issue = run("apace-author", "issue", "large-process", data=mask_task(revision), status=1)
    require(not issue.stdout and b"pure program" in issue.stderr, issue)
    require(author("reconcile", "large-process", "large-process", "large-draft") == draft,
            "Process reconciliation changed the draft")
    for old, new in (("helpers", "large-process"), ("large-process", "helpers")):
        result = json.loads(author("impact", old, new, "--json", status=1))
        require(result["reason"] == "target_mismatch", result)
    result = json.loads(author("scalar", "large-process", "system", "--json", status=1))
    require(result["status"] == "unknown", result)


def adoption():
    revision = author("list", "bug").split()[1]
    task = author("issue", "bug", data=b"(task repair (base " + revision + b""") (mode develop)
  (write plan_write contract body) (preserve exports))
""").strip()
    require((Path(os.environ["APACE_TASK_DIR"]) / os.fsdecode(task)).is_file(),
            "Missing issued task")
    report = json.loads(author("diff", "bug", "fixed", "--json"))
    decision = author("adopt", "bug", "fixed", task, report["report"]).strip()
    author("verify", "bug", task, "--adopt", decision,
           data=b"(change " + revision + b" (task " + task + b""")
  (set plan_write
    (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
      (require (le sent size))
      (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))
  (set plan_write (body (call step size sent count))))
""")


def exercise(compiler, work):
    os.chdir(work)
    unrelated = work / "unrelated"
    os.environ.update(LC_ALL="C", APACE_AUTHOR_BUILD=str(unrelated),
                      APACE_TASK_DIR=str(work / "issuer records"))
    kit = install(compiler, work)
    os.chdir("my project")
    for source, name in [
        ("docs/fixtures/reverse.apace", "reverse"),
        ("compiler/process/show.draft", "show.draft"),
        ("verification/scalar/tests/impact.apace", "helpers"),
        ("verification/tests/changed.apace", "bug"),
        ("verification/fixtures/a.apace", "fixed"),
    ]:
        shutil.copyfile(ROOT / source, name)
    cli_helpers()
    programs(kit)
    scalar()
    process_limits()
    adoption()
    subprocess.run([ROOT / "verification/recovery/run.py", kit], check=True)
    require(not unrelated.exists(), "Kit used the calling test runner's tools")


if __name__ == "__main__":
    if len(sys.argv) != 2 or not Path(sys.argv[1]).is_file() or not os.access(sys.argv[1], os.X_OK):
        print(f"Usage: {sys.argv[0]} PATH_TO_COMPILER_C", file=sys.stderr)
        sys.exit(2)
    os.umask(0o077)
    before = Path.cwd()
    with TemporaryDirectory(prefix="apace-tools.") as tmp:
        try:
            exercise(Path(sys.argv[1]).absolute(), Path(tmp).resolve())
        finally:
            os.chdir(before)
    print("Relocated author, verification, process, APX and inspector tools passed.")
