#!/usr/bin/env python3
"""Check the simulated release graph without installing or executing its products."""

import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
FILES = HERE.parent
sys.path.insert(0, str(FILES))
from fixtures import digest, reference, require
from signatures import verify

PROJECT = "@1252657d60bc5981aae6f4d1828782ac"
FIRST = "hf82168848d8246de446758457b902a5b60f97f7a6897cd285c14f3eac6e03436"
SECOND = "h1cbf3636cb4934a388dc33709f0701c809074e0678137bf862373bbb4b7b21d9"


def main():
    old, keys = verify((HERE / "1.trust").read_bytes(), "trust")
    new, next_keys = verify((HERE / "2.trust").read_bytes(), "trust")
    require(digest(old) == FIRST and digest(new) == SECOND, "Unexpected release policies")
    roots = f"(roots 2 {' '.join(keys)})"
    old, new = old.decode("ascii"), new.decode("ascii")
    require(roots in old.splitlines() and roots in new.splitlines() and next_keys == keys,
            "Both roots must sign both revisions")
    require(f"(revision 2) (previous {FIRST})" in new, "Broken policy link")

    # Pin the requested run and recipe independently of the release statement.
    build = reference((HERE / "build.apa").read_bytes())
    require(build == "449 h145ba4635ad09438d6e68584e5f1fcc9fc8df01923bfc183bf731258af4ed5ba",
            "Wrong selected run")
    report = (FILES / "reverse.apb").read_bytes()
    record = reference(report)
    first = report.splitlines(keepends=True)[0]
    recipe = digest(first)
    require(recipe == "hafe0f83d7f2f4f9cb437ad33af58fcf4b04f4de954696f468e78a1aa8dcd694c",
            "Wrong recipe")

    def check_claim(name, issuer, event, statement, scope):
        body, (key,) = verify((HERE / f"{name}.apa").read_bytes(), "apa")
        expected = f"(apa 0 (project {PROJECT}) (issuer {issuer}) (event {event}) (time none) {statement})\n"
        require(body == expected.encode("ascii"), f"Wrong {name} statement")
        grant = f"(issuer {issuer} {key} {scope})"
        require(grant in old.splitlines(), f"Missing {name} grant in revision 1")
        if name == "build":
            require(f"(issuer {issuer} " not in new, "Builder still present in revision 2")
        else:
            require(grant in new.splitlines(), f"Missing {name} grant in revision 2")

    check_claim("release", "@02bff14f9a09dda1b7ee1d08b2c03dc1", "@81e56dc1e2deaea9b48e6dab35f65156",
                f"(released (0 1 0) (build {build}))", f"(released (0 1 0) (recipe {recipe}))")
    check_claim("build", "@2b04dde70065ef8d9679588a915224d0", "@1c820b1a61ff0de930f821967e657e7a",
                f"(built (record {record}) (via))", f"(built (recipe {recipe}))")
    check_claim("rebuild", "@18e97d8b26501bbb018386d7e3338c46", "@0c52c337c5af0af6c69a5e54e8a93e6b",
                f"(reproduced (record {record}) (via))", f"(reproduced (record {record}))")
    print("Revision 1 covers the publisher, builder and rebuilder.")
    print("Revision 2 removes the builder. The selection loses support.")

    source = (FILES / "reverse.apace").read_bytes()
    plan = (FILES / "reverse.plan").read_bytes()
    image = bytes.fromhex((FILES / "reverse.apx.hex").read_text("ascii"))
    entry = "@be55317a27744f08a522b08f10bb2f76"
    require(f"(source {reference(source)}) (entry {entry})" in first.decode("ascii"), "Wrong entry")
    products = f"(products (plan {reference(plan)}) (image {reference(image)}))"
    require(products in report.decode("ascii").splitlines(), "Wrong build products")
    header = (f"(apv 0 (source {digest(source)}) (image {digest(image)}) "
              f"(entry {entry}) (model exchange_x86_64 0))")
    require((FILES / "reverse.apv").read_bytes().split(b"\n", 1)[0] == header.encode("ascii"),
            "Wrong APV subject")
    print("APB, source, plan, APX and APV subjects agree. Evidence replay is separate.")


if __name__ == "__main__":
    main()
