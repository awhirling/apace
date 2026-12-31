#!/usr/bin/env python3
"""Reconstruct and replay a fixed selection. Leave APX images and APV files inert."""

from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from fixtures import ROOT, author, digest, pin, require

sys.path[:0] = [str(ROOT / name) for name in ("host-evidence", "provider-evidence", "adapter-evidence")]
from subjects import ADAPTER, BASE, CONTROLLER, HOST, PROVIDER, QUEUE, model, sources
from closure import closure
from evidence import evidence
from examples import examples
from native import native

DIR = ROOT / "host-evidence"
SERVICE = "h6161224840a3b047b9a457c3a5ccef5864573c1c717e9a0a3fc8b8a2411633ed"
IMAGE = "ha0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34"
TURN = "@be1846a3ca87418fb34ed07cef5ed514"
COMMIT = "@8a8c2c5849bd4b688d9cd2aa03a8c697"
SUBJECTS = {
    "base": BASE,
    "charge": "h0d5135fb10aa5406945ec021e6a8ea96df4847fc8916d873d7b1ae038d8f2b8a",
    "early": "hfa59f114eb638e8aa8688e81099c31f331e9e9deb40d8319758f7925eb8371da",
    "repeat": "h213d618cb2d4220324e18c15b24c002767f1145d7a0a54cedf87837e90fbf83c",
    "revoke": "he78d754988dd273b629ca8dbe8936004c307cd3ae08bb0f44928c1ebb882a4a4",
    "wake": "ha61b58a5a46ce50f3d82a4d56d887905ba5ead303f88e940131dfc55eb01a979",
}


def prepare(work):
    sources(work)
    for name, subject in SUBJECTS.items():
        if name != "base":
            draft = author("change", DIR / "host.apace", data=(DIR / f"{name}.change").read_bytes())
            path = work / subject
            path.write_bytes(draft)
            pin(path, subject)

    # Check the other three subjects before deriving the product.
    require(digest((ROOT / "service-build/writer.apace").read_bytes()) == SERVICE, "Writer source")
    image = bytes.fromhex((ROOT / "service/writer.apx.hex").read_text())
    require(digest(image) == IMAGE, "Writer image")
    for path, header in (
        ("service-evidence/writer.apv", f"(apv 1 (source {SERVICE}) (image {IMAGE}) "
         f"(turn {TURN}) (commit {COMMIT}) (model prefix_x86_64 0))"),
        ("provider-evidence/queue.apv", f"(apv 2 (source {PROVIDER}) (entry {QUEUE}) (model queue_write 0))"),
        ("adapter-evidence/adapter.apv", f"(apv 3 (source {CONTROLLER}) (entry {ADAPTER}) (model callback_write 0))"),
    ):
        require((ROOT / path).read_bytes().startswith(header.encode() + b"\n"), f"Header of {path}")
        subprocess.run([sys.executable, (ROOT / path).with_name("check.py")], check=True)


def replay(work, baseline, domain):
    # Compile pinned functions beside one private batch driver. Every draft
    # receives the same reference states, regardless of earlier answers.
    frames, expected = native(baseline, domain)
    require(len(frames) == 32701 * 16, "Native input length")
    for name, subject in SUBJECTS.items():
        program = [b"(apace 0)\n"]
        for identity in (subject, CONTROLLER, PROVIDER):
            _, definitions = (work / identity).read_bytes().split(b"\n", 1)
            program.append(definitions.replace(b"(export run)", b"(export)"))
        program.append((DIR / "batch.apace").read_bytes())
        runner = work / f"{name}.runner"
        author("build", "-", runner, data=b"".join(program))
        actual = subprocess.check_output([runner], input=frames)
        require(len(expected[name]) == 32701 * 14, f"Native output length for {name}")
        require(actual == expected[name], f"Unexpected native results for {name}")
        require(name == "base" or actual != expected["base"], f"The {name} edit escaped comparison")
    print("Native replay passed 31,904 host, 136 adapter and 661 queue calls for each of six builds.")


def proofs(models, domain):
    def expect(expected, name, *files):
        header = (f"(apv 4 (host {SUBJECTS[name]} {HOST}) (service {SERVICE} {IMAGE} {TURN} {COMMIT}) "
                  f"(provider {PROVIDER} {QUEUE}) (adapter {CONTROLLER} {ADAPTER}) (model writer_handover 0))")
        actual = evidence(models[name], domain, header, files)
        require(actual == expected, f"Expected {expected}, got {actual} for {name}")

    full = (DIR / "host.apv").read_bytes()
    ok = "established 31904/31904"
    empty = "unknown 0/31904 start"
    expect(ok, "base", full)
    expect(empty, "base")
    expect(empty, "early", full)

    # Groups are indivisible. A proposed count never sets the search bound.
    rest = full.replace(b" (wake 2008)", b"")
    end = re.sub(rb"\(cases .* \(wake ", b"(cases (wake ", full)
    expect("unknown 2008/31904 start", "base", end, end)
    expect("unknown 29896/31904 wake", "base", rest, end.replace(b"wake 2008", b"wake 2007"))
    expect(ok, "base", rest, end)
    expect(empty, "base", full.replace(b"states 16660", b"states 16659"))

    # Malformed evidence or a different component cannot supply a derivation.
    for old, new in (
        (b"(service h6", b"(service h7"), (b" ha0bb", b" hb0bb"),
        (b"(provider hf", b"(provider he"), (b"(adapter hf", b"(adapter he"),
        (b"(wake 2008)", b"(wake 02008)"), (b"(wake 2008)", b"(wake 2008) (wake 2008)"),
        (b"(wake 2008)", b"(wake 2008) (start 3440)"),
    ):
        expect(empty, "base", end.replace(old, new, 1))
    expect(empty, "base", end + end.splitlines(keepends=True)[-1])
    expect(empty, "base", end[:-1])
    expect(empty, "base", end + b"\x00\n")

    # A failed attempt leaves a gap. A checked first disagreement refutes it.
    attempt = end.replace(BASE.encode(), SUBJECTS["wake"].encode())
    expect(empty, "wake", attempt)
    counter = {name: (DIR / f"{name}.apv").read_bytes() for name in SUBJECTS if name != "base"}
    expect("refuted 3 report", "charge", counter["charge"])
    expect("refuted 6 move", "early", counter["early"])
    expect("refuted 8 start", "revoke", counter["revoke"])
    expect("refuted 15 commit", "repeat", counter["repeat"])
    expect("refuted 16 wake", "wake", attempt, counter["wake"])
    expect(empty, "early", counter["early"].replace(b"observed 2", b"observed 1"))
    expect(empty, "early", counter["early"].replace(b"pause move", b"pause move move"))
    expect(empty, "wake", counter["wake"].replace(b" drain ", b" ", 1))
    expect(empty, "charge", counter["charge"].replace(b"events start", b"events publish start"))
    expect(empty, "charge", counter["charge"].replace(b"observed 1", b"observed 01"))
    print("APV 4 passed 16,660 states, 371,924 transitions and five counterexamples.")


def main(work):
    prepare(work)
    models = {name: model(work, subject) for name, subject in SUBJECTS.items()}
    baseline = models["base"]
    domain = closure(baseline)
    require(domain.stats == (16660, 371924, 314808, 31904), "Unexpected host closure")
    replay(work, baseline, domain)
    examples(baseline)
    proofs(models, domain)


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        main(Path(directory))
