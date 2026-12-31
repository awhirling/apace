#!/usr/bin/env python3
"""Build the same Apace applications on both hosts and compare observable behavior."""

import os
from pathlib import Path
import resource
import select
import signal
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from process_test import (LINUX, PROCESS, RESERVE, SYSTEM, bad_signatures, close_stdin,
                          compile_image, invoke, reject, require)

TESTS = PROCESS / "tests"
SUCCESS = b"Compiled successfully.\n"
COUNT = b"""(apace 0)
(fn count_arguments (export run)
  (contract (in (input (array u8 0)) (used u32))
    (out (pair u8 (pair (array u8 0) u32))) (require true) (ensure true))
  (body (pair (convert u8 (call io_argc)) (pair (bytes 0 "") (u32 0)))))
"""


def check_diagnostic(build, path, *options):
    text = path.read_text()
    offset = text.index("4294967296")
    line = text.count("\n", 0, offset) + 1
    column = offset - text.rfind("\n", 0, offset)
    result = invoke(build, "--check", *options, path, status=1)
    expected = f"{path}:{line}:{column}: A u32 literal cannot exceed 4294967295."
    require(not result.stdout and expected.encode() in result.stderr,
            f"Expected {expected!r}, got {result.stdout!r} and {result.stderr!r}")


def check_count(work, stream, build, author):
    # Both file and stdin drafts must resolve io_argc without handwritten IDs.
    for args in (
        ("--unknown", "source"),
        ("--check", "--check", "source"),
        ("--canonical", "--canonical", "--check", "source"),
        ("--heap-bytes", "1", "--heap-bytes", "2", "--check", "source"),
        ("--heap-bytes",),
        ("--init", ""),
    ):
        result = invoke(build, *args, status=2)
        require(not result.stdout and b"Usage:" in result.stderr, f"Expected usage for {args}")
    stdin_program = invoke(build, "--init", "-", input=COUNT).stdout
    require(invoke(build, "--canonical", "--check", "-", input=stdin_program).stdout == SUCCESS,
            "Failed to check the draft initialized from stdin.")

    draft = work / "count.draft"
    draft.write_bytes(COUNT)
    source = work / "count.apace"
    source.write_bytes(invoke(build, "--init", draft).stdout)
    invoke(build, source, work / "count")
    require(((work / "count").stat().st_mode & 0o777) == 0o700, "Unexpected executable mode.")
    # argc includes argv[0]. Check preservation of status 255 and the narrowing fault.
    invoke(work / "count", *(["x"] * 254), status=255)
    invoke(work / "count", *(["x"] * 255), status=70)

    # Check offsets in both editable quoted text and expanded canonical input.
    quoted = work / "quoted.apace"
    quoted.write_text(source.read_text().replace("(pair (convert u8 (call io_argc))",
                                                 '\n    (pair (at (bytes 5 "abc") (u32 0))'))
    require(invoke(build, "--check", quoted).stdout == SUCCESS, "Quoted source did not compile.")
    bad = work / "bad.apace"
    bad.write_text(quoted.read_text().replace('(bytes 5 "abc") (u32 0)', '(bytes 5 "abc") (u32 4294967296)'))
    check_diagnostic(build, bad)
    canonical = work / "bad.canon"
    canonical.write_bytes(invoke(author, "canon", bad).stdout)
    check_diagnostic(build, canonical, "--canonical")

    # The private arrays together exceed the aggregate stream limit.
    large = work / "large.apace"
    large.write_text(source.read_text() + (LINUX / "reserve.apace").read_text().replace("268423120", "240000000"))
    canonical = work / "large.canon"
    canonical.write_bytes(invoke(author, "canon", large).stdout)
    invoke(stream, input=canonical.read_bytes(), status=1)
    require(invoke(build, "--check", "-", input=large.read_bytes()).stdout == SUCCESS, "Large stdin rejected.")
    require(invoke(build, "--canonical", "--check", canonical).stdout == SUCCESS, "Large canonical input rejected.")
    unwanted = work / "unwanted"
    invoke(build, "--check", source, unwanted, status=2)
    require(not unwanted.exists(), "Check created an executable.")
    return source.read_text()


def check_frames(work, build, process):
    # A disconnected reserve fits. Connecting it with the last permitted use
    # must exceed the limit, even though the function is never called.
    reserve = (LINUX / "reserve.apace").read_text().replace("268423120", "268435000")
    aliases = "".join(f"(use alias{i} {SYSTEM}) " for i in range(1, 254))
    calls = (LINUX / "calls.apace").read_text().replace("(let data ", aliases + "(let data ")
    separate = "(apace 0)\n" + (PROCESS / "import.apace").read_text() + reserve + calls
    path = work / "separate"
    path.write_text(separate)
    invoke(build, "--canonical", "--check", path)
    connected = separate.replace("(let data ", f"(use reserve {RESERVE}) (let data ")
    reject(process, connected, 4, 8)
    reject(process, connected.replace("(let data ", f"(use extra {SYSTEM}) (let data "), 4, 6)
    reject(process, separate.replace(reserve, reserve.replace("(body ", f"(body (use cycle {RESERVE}) ")), 2, 0)
    reject(process, separate.replace("268435000", "268435457"), 4, 8)


def check_buffers(work, build, author):
    # Permit the header and one record. Simulate allocation failure at byte
    # 513, then check the old contents and reuse the surviving block.
    source = work / "buffers.apace"
    snapshot = invoke(author, "focus", source, "io_resize").stdout.splitlines()[0].split()[1]
    change = b"""(change %s
  (set io_resize
    (body (and (le count (u32 2)) (eq (call io_request (u32 25) id count) (u32 0)))))
  (set entry
    (body
      (let ok
        (match (call io_buffer_open (u32 513))
          (none false)
          ((some id)
            (and (call io_buffer_extend id (fill u8 8192 65) (u32 512))
            (and (not (call io_buffer_push id 66))
            (and (call has_length id (u32 512))
            (and (call has_byte id (u32 511) 65)
            (and (call io_buffer_truncate id (u32 511))
            (and (call io_buffer_push id 67)
            (and (call has_byte id (u32 511) 67)
                 (call io_buffer_close id))))))))))
        (pair (if ok 0 1) (pair input (u32 0)))))))
""" % snapshot
    refused = work / "refused.apace"
    refused.write_bytes(invoke(author, "change", source, input=change).stdout)
    invoke(build, refused, work / "refused")
    invoke(work / "refused")


def limit_file(size):
    def apply_limit():
        signal.signal(signal.SIGXFSZ, signal.SIG_IGN)
        resource.setrlimit(resource.RLIMIT_FSIZE, (size, size))

    return apply_limit


def check_drafts(work, build, author, source):
    def from_draft(draft, *options):
        program = work / f"{draft.stem}.apace"
        program.write_bytes(invoke(build, "--init", draft).stdout)
        exe = work / draft.stem
        invoke(build, *options, program, exe)
        return exe

    # Frame reuse, scratch vectors, buffer growth and launching child processes.
    for name in ("frames", "scratch", "buffers", "child"):
        result = invoke(from_draft(TESTS / f"{name}.draft"), cwd=work)
        require(not result.stdout and not result.stderr, f"Unexpected output from {name}")
    check_buffers(work, build, author)

    # Seek to 4 GiB - 1 and 4 GiB without allocating a large file.
    seek = from_draft(TESTS / "seek.draft")
    data = work / "data"
    data.write_bytes(b"AB")
    with data.open("rb") as file:
        invoke(seek, stdin=file)
    require(data.read_bytes() == b"AB", "Seek changed the input file.")
    invoke(seek, "pipe", input=b"AB")
    limit = from_draft(TESTS / "file-limit.draft")
    invoke(limit, preexec_fn=limit_file(0))
    for size in (512, 1024):
        invoke(limit, "limited", preexec_fn=limit_file(size))

    show = from_draft(PROCESS / "show.draft", "--canonical")
    require(invoke(show, source, preexec_fn=close_stdin).stdout == source.read_bytes(), "Wrong file contents.")
    alias = work / "alias"
    alias.symlink_to(source.name)
    require(not invoke(show, alias, status=1).stdout, "Unexpected output for symlink.")


def check_rejections(work, count, source, stream, build, process):
    # These compile as stream programs. Both the process driver and underlying
    # compiler must reject lookalike imports and nonzero stream capacities.
    changed = work / "changed.apace"
    rejected = work / "rejected"
    programs = list(bad_signatures(count, dummy="0"))
    programs.append((PROCESS.parent / "fixtures/words.apace").read_text())
    for text in programs:
        changed.write_text(text)
        compile_image(stream, text)
        result = invoke(build, "--check", changed, status=1)
        require(not result.stdout and result.stderr, "Expected only a check diagnostic.")
        require(invoke(build, changed, rejected, status=1).stderr, "Missing build diagnostic.")
        require(not rejected.exists(), "Published a rejected program.")
        reject(process, text)

    existing = work / "existing"
    existing.write_bytes(b"keep")
    require(invoke(build, source, existing, status=1).stderr, "Expected rejection of existing output.")
    require(existing.read_bytes() == b"keep", "Existing file changed.")
    link = work / "link"
    link.symlink_to("missing")
    require(invoke(build, source, link, status=1).stderr, "Expected rejection of symlink.")
    require(link.is_symlink() and not link.exists(), "Replaced or followed an output symlink.")


def check_streams(work, app):
    invoke(app, stdin=subprocess.DEVNULL, status=64)
    long = "x" * 8191
    for value in ("", "a b\nc", long):
        result = invoke(app, "a", "", value, preexec_fn=close_stdin, status=23)
        require(result.stdout == value.encode() and result.stderr == b"!", "Argument transfer failed.")
    invoke(app, "o", long + "y")

    # Little-endian words at offsets 1 and 8188. The last successful write
    # must end exactly at the end of the array.
    block = b"xabcd" + bytes(8183) + b"\xfe\xff\xff\xff"
    data = work / "input"
    data.write_bytes(block)
    with data.open("rb") as file:
        require(invoke(app, "b", stdin=file).stdout == b"xxy", "Failed block bounds check.")
    payload = block * 2 + b"\x00\xff\r\n\x80"
    data.write_bytes(payload)
    require(invoke(app, "c", input=payload).stdout == payload, "Stream copy differs.")
    require(not invoke(app, "c", stdin=subprocess.DEVNULL).stdout, "Unexpected bytes after EOF.")
    with data.open("rb") as file:
        invoke(app, "c", stdin=file, status=3, preexec_fn=lambda: os.close(1))
    partial = work / "partial"
    with data.open("rb") as file, partial.open("wb") as out:
        invoke(app, "c", stdin=file, stdout=out, status=3, preexec_fn=limit_file(512))
    require(0 < partial.stat().st_size < len(payload), "Expected a partial write.")


def check_files(work, app):
    root = work / "store root"
    root.mkdir()
    for path in ("k", "m"):
        (root / path).write_bytes(b"original")
    (root / "s").symlink_to("m")
    (root / "h").symlink_to(".")
    # The app creates d/x, links it to j, moves d/x to k exclusively,
    # replaces m with j and removes d. Both final names share the inode.
    invoke(app, "f", root.name, cwd=work)
    require((root / "k").read_bytes() == b"A\x00\xff" and (root / "k").samefile(root / "m"), "Link mismatch.")
    require(not (root / "d").exists() and not (root / "j").exists(), "Unexpected files after rename.")
    require((root / "s").is_symlink() and (root / "h").is_symlink(), "Symlink removed.")
    names = work / "names"
    names.mkdir()
    name = "entry with\nline break"
    (names / name).touch()
    require(invoke(app, "n", names.name, cwd=work).stdout == name.encode(), "Directory entry mismatch.")


def check_locks(work, app):
    # Wait for the holder's marker before the competing open. Releasing it
    # with a byte on stdin avoids timing assumptions or a polling loop.
    lock = work / "lock"
    lock.write_bytes(b"retained")
    with subprocess.Popen([app, "h", lock.name], cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as holder:
        try:
            require(select.select([holder.stdout], [], [], 30)[0], "Timed out acquiring lock.")
            require(holder.stdout.readline() == b"x\n", "Missing lock marker.")
            invoke(app, "p", lock.name, cwd=work)
            holder.communicate(input=b"x", timeout=30)
            require(holder.returncode == 0, f"Lock holder exited {holder.returncode}.")
        finally:
            if holder.poll() is None:
                holder.kill()
    invoke(app, "l", lock.name, cwd=work)
    require(lock.read_bytes() == b"retained", "Lock operation changed file contents.")


def run(work, stream, tools):
    build = tools / "apace-process"
    author = tools / "lib/apace-author"
    process = tools / "lib/compiler"
    subprocess.run([sys.executable, PROCESS.parent / "c/collections/tests/run.py", build], check=True)
    source = work / "test.apace"
    source.write_bytes(b"(apace 0)\n" + b"".join((PROCESS / path).read_bytes() for path in
                                                ("import.apace", "io.apace", "stat.apace", "tests/cases.apace")))
    app = work / "process cases"
    invoke(build, source, app)
    os.environ["APACE_AUTHOR_BUILD"] = str(tools / "lib")
    count = check_count(work, stream, build, author)
    check_frames(work, build, process)
    check_drafts(work, build, author, source)
    check_rejections(work, count, source, stream, build, process)
    check_streams(work, app)
    check_files(work, app)
    check_locks(work, app)


def main():
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    if len(sys.argv) not in (2, 3) or not Path(sys.argv[1]).is_file() or not os.access(sys.argv[1], os.X_OK):
        print(f"Usage: {sys.argv[0]} COMPILER_C [PROCESS_TOOLS]", file=sys.stderr)
        return 2
    stream = Path(sys.argv[1]).absolute()
    with tempfile.TemporaryDirectory(prefix="apace-process-tests.") as tmp:
        work = Path(tmp).absolute()
        if len(sys.argv) == 3:
            tools = Path(sys.argv[2]).absolute()
        else:
            tools = work / "process tools"
            subprocess.run([sys.executable, PROCESS / "build.py", stream, tools], check=True)
        run(work, stream, tools)
    print("Process arguments, child processes, streams, buffers, vectors, bounds, files, directories and locks passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
