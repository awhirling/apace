#!/usr/bin/env python3
"""Replay the local release policy for the six-byte writer. The images stay inert."""

import itertools
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FILES = HERE.parent
BUILD = FILES / "service-build"
PROOF = FILES / "service-evidence"
sys.path.insert(0, str(FILES))
from fixtures import digest, reference, require
from signatures import verify

# Independent policy inputs. A submitted APA cannot introduce a key or recipe.
PROJECT = "@e9a35746569dc68e51b8b17c8720aa79"
A = ("@2aa4805dd7f9d5f7e28a533d69a42d22",
     "kd991ba259581462a2a0412da44479e2b5c4bd2f442c8034c5209145b1117adc5")
B = ("@66ee9e438ad79bbae35dd5f289abeb6b",
     "kca8d560bc60fc7383f25295c08cf544707b511fd5c8a4058d6bbef95b9abbd5f")
PUBLISHER = ("@62c801b7331dff96519c1bba68bb4086",
             "k892ae0a969133aba84c6067cb803b01e983c1cf1bbe16c7eeced0d941b0c052d")
RECIPE = "hc4cedd6539b73ed3ec89db032858af30a88f8a3f85407baa46cbc1ac7054d613"
RUN_A = "448 h5f2c2e2f95c459ef41c93ada3b0fab6ac2669f4352db49139451a4778c737521"
RUN_B = "448 h9478478d782805cfbba4b1acba435a735ed4f54fb8c24a2275aa7c0b4a8051a3"
TURN = "@be1846a3ca87418fb34ed07cef5ed514"
COMMIT = "@8a8c2c5849bd4b688d9cd2aa03a8c697"


def check_claim(data, signer, event, statement):
    issuer, key = signer
    require(len(data) <= 1024, "Oversized APA")
    body = f"(apa 1 (project {PROJECT}) (issuer {issuer}) (event {event}) (time none) {statement})\n"
    require(data.startswith(f"{body}(ed25519 {key} s".encode("ascii")), f"Unexpected APA for {event}")
    verify(data, "apa", version=1)


def check_publications(report):
    built_a = (HERE / "built_a.apa").read_bytes()
    built_b = (HERE / "built_b.apa").read_bytes()
    require(reference(built_a) == RUN_A and reference(built_b) == RUN_B and RUN_A != RUN_B,
            "Wrong build runs")
    built = f"(built (record {reference(report)}) (via))"
    check_claim(built_a, A, "@f8484e2f1563d001f3b126ad88becd31", built)
    check_claim(built_b, B, "@ee2609a77bfbe0cc82f54cea9086fb34", built)
    check_claim((HERE / "old.apa").read_bytes(), PUBLISHER, "@c1a804df5cdda54a50b40c16d8ebadb8",
                f"(released (0 1 0) (build {RUN_A}))")
    check_claim((HERE / "new.apa").read_bytes(), PUBLISHER, "@2c113ef31e38cdb3b010bca9207d8c53",
                f"(released (0 1 1) (build {RUN_B}))")

    # Even a permitted selection needs a signature over that exact version.
    fork = (HERE / "fork.apa").read_bytes()
    event = "@f22fb22ede974f2dff2ca023832971eb"
    check_claim(fork, PUBLISHER, event, f"(released (0 1 0) (build {RUN_B}))")
    altered = fork.replace(b"(released (0 1 0)", b"(released (0 1 1)")
    try:
        check_claim(altered, PUBLISHER, event, f"(released (0 1 1) (build {RUN_B}))")
    except subprocess.CalledProcessError as error:
        if error.returncode != 1:
            raise
    else:
        raise SystemExit("Accepted a changed version under the original signature")


def check_graph(report, image):
    source = (BUILD / "writer.apace").read_bytes()
    plan = (BUILD / "writer.plan").read_bytes()
    recipe = (f"(apb 1 (source {reference(source)}) (turn {TURN}) (commit {COMMIT}) "
              "(lower suffix 0 reference) (emit service_x86_64 0 reference) (checks prefix 0))\n")
    products = f"(products (plan {reference(plan)}) (image {reference(image)}))\n"
    require(report.startswith((recipe + products).encode("ascii")), "Wrong APB graph")
    require(digest(recipe.encode("ascii")) == RECIPE, "Wrong recipe")
    header = (f"(apv 1 (source {digest(source)}) (image {digest(image)}) (turn {TURN}) "
              f"(commit {COMMIT}) (model prefix_x86_64 0))\n")
    require((PROOF / "writer.apv").read_bytes().startswith(header.encode("ascii")), "Wrong APV subject")


def guards(image, report):
    # Offsets are file positions. Pin the instructions and resolve every error
    # branch to trap 67. Derive the retained edge lists without using the APB.
    spans = {
        140: "0f0b",
        150: "8b450883f806",
        192: "8b4d008b45048b550883f806",
        210: "83f906742c83fa01",
        224: "743283fa04",
        235: "39c8",
        243: "83fa02742989450cc7451002000000c3",
        259: "39c8",
        267: "85d2",
        275: "c339c8",
        284: "83f806740a89450cc7451001000000c3",
        300: "8b4500034508",
        312: "83f806",
    }
    if not all(image.startswith(bytes.fromhex(code), offset) for offset, code in spans.items()):
        return False
    phases = [
        (1421, {156: 0x87}),
        (549, {204: 0x87, 218: 0x82, 229: 0x87, 237: 0x85, 261: 0x85, 269: 0x85, 278: 0x86}),
        (158, {306: 0x82, 315: 0x87}),
    ]
    expected = []
    for phase, (source, edges) in enumerate(phases):
        for offset, op in edges.items():
            if not image.startswith(bytes([0x0F, op]), offset):
                return False
            displacement, = struct.unpack_from("<i", image, offset + 2)
            if offset + 6 + displacement != 140:
                return False
        offsets = " ".join(map(str, edges))
        expected.append(f"(retain {phase} {source} 67 {offsets})")
    return expected == [line for line in report.decode("ascii").splitlines() if line.startswith("(retain ")]


def source_accepts(sent, result, tag):
    if sent > 6:
        return False
    if sent == 6:
        return result == sent and tag == 0
    if tag == 1:
        return sent < result <= 6
    return result == sent and tag != 0


def commit_accepts(sent, result, tag):
    if result > 6:
        return False
    if sent == 6:
        return result == sent and tag == 0
    if tag < 1:
        return False
    if tag == 1:
        return result > sent
    return tag <= 4 and result == sent


def check_decisions(image):
    # One exclusive slot, two places and one worker.
    def word(offset):
        return struct.unpack_from("<I", image, offset)[0]

    width, limit = word(20), word(44)
    require(width == limit == 6 and word(24) == word(40) == 1, "Wrong writer layout")
    workspace = max(word(entry + 20) for entry in (56, 84, 112))
    stack = max(word(entry + 24) for entry in (56, 84, 112))
    storage = 2 * ((width + 3) // 4 * 4) + 4 + 16 + 8 + 8 + workspace + stack
    require(storage == 92, "Wrong storage requirement")

    def decide(publication, revision, allowed, budget, provider):
        selected, recorded = {"old": (RUN_A, RUN_A), "new": (RUN_B, RUN_B),
                              "fork": (RUN_B, RUN_A)}[publication]
        if selected != recorded:
            return "conflict"
        if revision == 2 and selected == RUN_A:
            return "rejected"
        if allowed < limit or budget < storage:
            return "rejected"
        return "qualified" if provider else "incomplete"

    for expected, *case in [
        ("qualified", "old", 1, 6, 92, True),
        ("qualified", "new", 1, 6, 92, True),
        ("incomplete", "new", 1, 6, 92, False),
        ("rejected", "new", 1, 5, 92, True),
        ("rejected", "new", 1, 6, 91, True),
        ("rejected", "old", 2, 6, 92, True),
        ("qualified", "new", 2, 6, 92, True),
        ("conflict", "fork", 1, 6, 92, True),
        ("conflict", "fork", 2, 6, 92, False),
    ]:
        actual = decide(*case)
        require(actual == expected, f"Expected {expected}, got {actual} for {case}")


def main():
    report = (BUILD / "writer.apb").read_bytes()
    image = bytes.fromhex((FILES / "service/writer.apx.hex").read_text("ascii"))
    check_publications(report)
    check_graph(report, image)
    require(guards(image, report), "Unexpected writer guards")
    # Values above six need only preserve equality and relative order.
    for case in itertools.product(range(9), range(9), range(5)):
        require(source_accepts(*case) == commit_accepts(*case), f"Guard mismatch for {case}")
    carry = image[:308] + bytes(4) + image[312:]
    require(not guards(carry, report), "Missed a disabled carry guard")

    # Only launch the two local checks. No command comes from the release.
    for fixture in (BUILD, PROOF):
        subprocess.run([sys.executable, fixture / "check.py"], check=True)
    check_decisions(image)
    print("Service release cases passed for both selections, withdrawal and the competing history.")


if __name__ == "__main__":
    main()
