"""Offline checks for the two signed fixture layouts. No policy is installed."""

import re
import subprocess
import tempfile
from pathlib import Path

from fixtures import require


def verify(data, kind, version=0):
    """Verify every signature over exactly the preceding bytes, including the LF."""
    first = data.find(b"\n(ed25519 ")
    require(first > 0 and data.endswith(b"\n"), "Missing signed body or signatures")
    body = data[:first + 1]
    lines = data[first + 1:-1].split(b"\n")
    if kind == "apa":
        require(body.count(b"\n") == 1 and len(lines) == 1, "Expected one signed claim")
    media = f"application/vnd.apace.{kind}.v{version}"
    header = f"DSSEv1 {len(media)} {media} {len(body)} ".encode("ascii")

    keys = []
    with tempfile.TemporaryDirectory() as tmp:
        message = Path(tmp) / "message"
        public = Path(tmp) / "public.der"
        signature = Path(tmp) / "signature"
        message.write_bytes(header + body)
        for line in lines:
            match = re.fullmatch(rb"\(ed25519 k([0-9a-f]{64}) s([0-9a-f]{128})\)", line)
            require(match, "Malformed signature line")
            key, sig = (part.decode("ascii") for part in match.groups())
            require(not keys or keys[-1] < "k" + key, "Signers must be distinct and sorted")
            public.write_bytes(bytes.fromhex("302a300506032b6570032100" + key))
            signature.write_bytes(bytes.fromhex(sig))
            subprocess.run(
                ["openssl", "pkeyutl", "-verify", "-rawin", "-pubin", "-keyform", "DER",
                 "-inkey", public, "-in", message, "-sigfile", signature],
                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=True,
            )
            keys.append("k" + key)
    return body, keys
