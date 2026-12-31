#!/usr/bin/env python3
"""Interrupt the writer on either side of rename and check each recovery."""

import argparse
from contextlib import contextmanager
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
STREAM = b"ok=12\nok=13\n"
HOST = Path("state/host")
PROVIDER = Path("state/provider")


def build(kit, work):
    author = kit / "bin/apace-author"
    process = kit / "bin/apace-process"
    source = work / "source"
    source.write_bytes((HERE / "writer.apace").read_bytes() + (kit / "lib/process/lib/library.apace").read_bytes())
    subprocess.run([process, "--check", source], check=True)
    subprocess.run([process, source, work / "writer"], check=True)

    # Only the test worker reports each boundary and waits for a byte.
    base = subprocess.check_output([author, "focus", source, "install"], text=True).split()[1]
    proposal = f"""(change {base}
  (add (fn gate (export)
    (contract (in (mark u8)) (out bool) (require true) (ensure true))
    (body
      (and (call io_write (u32 1) (put (put (fill u8 8192 0) 0 mark) 1 10) (u32 2))
        (eq (second (call io_read (u32 0) (u32 1))) (u32 1))))))
  (set install
    (body
      (and (call gate 66)
      (and (call io_move dir (bytes 8192 "next") dir name (u32 1))
      (and (call gate 65) (call io_sync dir)))))))
"""
    changed = work / "test"
    changed.write_bytes(subprocess.check_output([author, "change", source], input=proposal.encode()))
    subprocess.run([process, "--canonical", changed, work / "paused"], check=True)


class Recovery(unittest.TestCase):
    def setUp(self):
        self.addCleanup(os.chdir, Path.cwd())

    def fresh(self, name, initialize=True):
        (self.work / name).mkdir()
        os.chdir(self.work / name)
        if initialize:
            self.expect(0, "init")

    def expect(self, status, *args, out=b""):
        result = subprocess.run([self.work / "writer", *map(str, args)], stdout=subprocess.PIPE)
        self.assertEqual((result.returncode, result.stdout), (status, out), args)

    def reply(self, count, *args):
        self.expect(0, *args, out=f"{count}\n".encode())

    def stream(self, end):
        self.expect(0, "show", out=STREAM[:end])
        self.assertEqual(PROVIDER.read_bytes()[:end], STREAM[:end])

    def ledger(self, *values):
        self.assertEqual(HOST.read_bytes()[42:48], bytes(values))

    def idle(self, end):
        self.ledger(end, 0, end, 0, 0, 0)

    def unknown(self):
        self.expect(65, "recover")
        self.expect(65, "d", "12", 3)
        self.expect(65, "show")

    @contextmanager
    def paused(self, target, *args):
        # Odd gates stop before rename. Even ones stop after it, before sync.
        with subprocess.Popen([self.work / "paused", *map(str, args)],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
            try:
                for step in range(1, target + 1):
                    if step > 1:
                        child.stdin.write(b"x")
                        child.stdin.flush()
                    self.assertEqual(child.stdout.readline(), b"B\n" if step % 2 else b"A\n", (target, args))
                yield
            finally:
                child.kill()
                child.wait()
            self.assertEqual(child.returncode, -signal.SIGKILL)

    def crash(self, *args):
        with self.paused(*args):
            pass

    def test_restart_points(self):
        # The 20 restart points in docs/fixtures/recovery. One pending intent
        # can conceal zero through three published bytes.
        for cursor, key, text in ((3, "d", "12"), (9, "j", "13")):
            for n in range(4):
                room = n or 3
                for gate in ((4, 6, 8) if n else (3,)):
                    with self.subTest(cursor=cursor, n=n, gate=gate):
                        self.fresh(f"{cursor}-{n}-{gate}")
                        self.reply(3, "a", "ok=12", 3)
                        if cursor == 9:
                            self.reply(3, "d", "12", 3)
                            self.reply(3, "g", "ok=13", 3)
                        self.crash(gate, key, text, room)
                        end = cursor + n
                        self.stream(end)
                        if gate in (3, 4):
                            self.ledger(cursor, 1, cursor, 3, 0, ord(key))
                        elif gate == 6:
                            self.ledger(cursor, 2, end, 0, n, ord(key))
                        else:
                            self.idle(end)

                        prior = PROVIDER.stat().st_ino
                        if gate == 8:
                            self.expect(0, "recover")
                        else:
                            self.reply(room, "recover")
                        if n:
                            self.assertEqual(PROVIDER.stat().st_ino, prior)
                        self.idle(cursor + room)
                        self.stream(cursor + room)

                        prior = HOST.stat().st_ino, PROVIDER.stat().st_ino
                        self.expect(0, "recover")
                        self.reply(room, key, text, 3)
                        self.expect(65, key, "XX", 3)
                        self.assertEqual((HOST.stat().st_ino, PROVIDER.stat().st_ino), prior)
                        if room < 3:
                            self.reply(3 - room, chr(ord(key) + room), text[room:], 3)
                        self.stream(cursor + 3)
                        self.idle(cursor + 3)

    def test_repeated_crash(self):
        self.fresh("repeated")
        with self.paused(1, "a", "ok=12", 3):
            self.expect(75, "a", "ok=12", 3)
            self.expect(75, "recover")
        self.expect(0, "recover")
        self.stream(0)
        self.crash(2, "a", "ok=12", 3)
        self.expect(65, "a", "ok=13", 3)
        self.expect(65, "d", "12", 2)
        self.crash(1, "recover")
        Path("state/next").write_bytes(b"torn")
        with self.paused(2, "a", "ok=12", 1):
            self.expect(75, "a", "ok=12", 1)
            self.expect(75, "b", "k=12", 1)
        self.stream(1)
        self.ledger(0, 1, 0, 6, 0, 97)
        prior = PROVIDER.stat().st_ino
        for gate in (1, 1, 2, 1, 2):
            self.crash(gate, "recover")
            self.stream(1)
            self.assertEqual(PROVIDER.stat().st_ino, prior)
        self.expect(0, "recover")
        self.idle(1)
        self.reply(1, "a", "ok=12", 3)
        self.reply(3, "b", "k=12", 3)
        self.reply(2, "e", "2", 2)
        self.reply(3, "g", "ok=13", 3)
        self.reply(3, "j", "13", 3)
        self.reply(1, "a", "ok=12", 3)
        self.stream(12)
        self.idle(12)

    def test_failed_replacement_and_lost_reply(self):
        self.fresh("failure")
        self.crash(2, "a", "ok=12", 2)
        intent = HOST.read_bytes()
        Path("state/next").mkdir()
        self.expect(74, "recover")
        Path("state/next").rmdir()
        self.stream(0)
        self.crash(2, "a", "ok=12", 2)
        self.assertEqual(intent, HOST.read_bytes())
        self.stream(2)
        self.reply(2, "recover")
        # Start with no writable stdout. The failed receipt must still be replayable.
        failed = subprocess.run([self.work / "writer", "c", "=12", "2"], preexec_fn=lambda: os.close(1))
        self.assertEqual(failed.returncode, 74)
        self.reply(2, "c", "=12", 3)
        self.stream(4)
        self.idle(4)

    def test_interrupted_init(self):
        self.fresh("incomplete", initialize=False)
        self.unknown()
        self.crash(2, "init")
        self.unknown()
        self.expect(74, "init")
        self.assertFalse(HOST.exists())

    def test_invalid_records(self):
        self.fresh("invalid")
        empty = HOST.read_bytes()
        self.reply(3, "a", "ok=12", 3)
        idle, before = HOST.read_bytes(), PROVIDER.read_bytes()
        self.crash(4, "d", "12", 1)
        pending, applied = HOST.read_bytes(), PROVIDER.read_bytes()
        self.expect(65, "a", "ok=12", 3)
        self.expect(65, "d", "13", 3)
        self.expect(65, "e", "2", 3)
        self.assertEqual((HOST.read_bytes(), PROVIDER.read_bytes()), (pending, applied))
        for image in (HOST, PROVIDER):
            original = image.rename("original")
            self.unknown()
            self.assertFalse(image.exists())
            image.symlink_to("../original")
            self.unknown()
            self.assertTrue(image.is_symlink())
            image.unlink()
            os.link(original, image)
            self.unknown()
            image.unlink()
            data = original.read_bytes()
            image.write_bytes(data[:71])
            self.unknown()
            image.write_bytes(data + b"x")
            self.unknown()
            for offset in (0, 28, 29, 30, 42, 43, 44, 45, 46, 47, 48, 51, 60, 63, 71):
                damaged = data[:offset] + b"\xff" + data[offset+1:]
                image.write_bytes(damaged)
                self.unknown()
                self.assertEqual(image.read_bytes(), damaged)
            original.replace(image)

        # The last acceptance must be released and carry the original outcome.
        PROVIDER.write_bytes(applied[:63] + b"\0" + applied[64:])
        self.unknown()
        PROVIDER.write_bytes(applied)
        HOST.write_bytes(idle)
        self.unknown()
        HOST.write_bytes(pending)
        self.crash(2, "recover")
        recorded = HOST.read_bytes()
        PROVIDER.write_bytes(before)
        self.unknown()
        PROVIDER.write_bytes(applied)
        self.reply(1, "recover")
        self.reply(2, "e", "2", 2)
        committed = HOST.read_bytes()
        for prior in (empty, pending, recorded):
            HOST.write_bytes(prior)
            self.unknown()
            self.assertEqual(HOST.read_bytes(), prior)
        HOST.write_bytes(committed)
        self.stream(6)
        self.fresh("foreign")
        for image in (HOST, PROVIDER):
            shutil.copy(self.work / "invalid" / image, image)
        self.unknown()

    def test_all_receipts(self):
        self.fresh("full")
        self.expect(64)
        self.expect(64, "initx")
        for room in (0, 4, 11):
            self.expect(64, "a", "ok=12", room)
        self.expect(64, "aa", "ok=12", 1)
        self.expect(64, "m", "ok=12", 1)
        self.expect(65, "a", "ok=12\n", 1)
        self.expect(65, "a", "ok=1", 1)
        self.expect(65, "b", "k=12", 1)
        for i, key in enumerate("abcdefghijkl"):
            text = STREAM[i:].partition(b"\n")[0].decode()
            self.reply(1, key, text, 1)
            self.reply(1, key, text, 3)
        self.expect(0, "recover")
        self.expect(74, "init")
        self.reply(1, "a", "ok=12", 3)
        self.idle(12)
        self.stream(12)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path, metavar="APACE_TOOLKIT")
    kit = parser.parse_args().kit.resolve()
    if not os.access(kit / "bin/apace-process", os.X_OK):
        parser.error("Supply a toolkit containing bin/apace-process.")
    os.umask(0o077)
    os.environ["LC_ALL"] = "C"
    with tempfile.TemporaryDirectory(prefix="writer.") as directory:
        Recovery.work = Path(directory).resolve()
        build(kit, Recovery.work)
        unittest.main(argv=[__file__])
