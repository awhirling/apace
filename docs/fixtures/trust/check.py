#!/usr/bin/env python3
"""Replay root rotation and both publisher signatures in the offline fixture."""

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from fixtures import digest, reference, require
from signatures import verify


def threshold(body, signers):
    match = re.search(r"^\(roots ([0-9]+)((?: k[0-9a-f]{64})+)\)$", body, re.MULTILINE)
    require(match, "Missing roots")
    minimum = int(match[1])
    count = len(set(match[2].split()).intersection(signers))
    require(count >= minimum >= 2, "Root threshold not met")


def main():
    previous = "none"
    policies = {}
    for n in range(1, 5):
        body, keys = verify((HERE / f"{n}.trust").read_bytes(), "trust")
        policy = policies[n] = body.decode("ascii")
        require(f"(revision {n}) (previous {previous})" in policy, f"Broken link at revision {n}")
        previous = digest(body)
        if n == 1:
            require(previous == "hb9e5b6d02e88c8617e3cbfe734450c096d1ffc1487de19877012c267d9afc520",
                    "Wrong initial trust record")
        else:
            threshold(policies[n - 1], keys)
        threshold(policy, keys)
        print(f"Revision {n}  {previous}")
    require(previous == "h082a0e4569111d85c5954580f9bd66ed526a809368f5085668dac695a63d7fff",
            "Wrong final trust record")

    # The publisher and selected build must stay the same across key changes.
    apa = HERE.parent / "apa"
    build = (apa / "build.apa").read_bytes()
    require(len(build) == 610, "Wrong selected build size")
    original = None
    for path in (apa / "release.apa", HERE / "renewed.apa"):
        claim = path.read_bytes()
        body, (key,) = verify(claim, "apa")
        text = body.decode("ascii")
        match = re.search(r"\(issuer (@[a-f0-9]{32})\)", text)
        require(match, "Missing publisher")
        issuer = match[1]
        require(f"(released (0 1 0) (build {reference(build)}))" in text, "Wrong build")
        grant = f"(issuer {issuer} {key} (released "
        if original is None:
            original = issuer
            require(grant in policies[1], "Missing original grant")
            require(len(claim) == 452 and f"(keep {key} {reference(claim)})" in policies[2].splitlines(),
                    "Missing retained release")
            for n in (3, 4):
                require(f"(revoke {key})" in policies[n].splitlines(), f"Missing revocation in {n}")
        else:
            require(issuer == original, "Publisher changed")
            for n in (2, 3, 4):
                require(grant in policies[n], f"Missing renewed grant in {n}")
    print("Verified root transitions and both publisher signatures.")


if __name__ == "__main__":
    main()
