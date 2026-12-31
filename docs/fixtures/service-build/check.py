#!/usr/bin/env python3
"""Rebuild the inert APX image and APB report from the proposed writer source."""

import re
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from fixtures import digest, reference

TURN = "@be1846a3ca87418fb34ed07cef5ed514"
COMMIT = "@8a8c2c5849bd4b688d9cd2aa03a8c697"
SOURCE = (HERE / "writer.apace").read_bytes()
PHASES = ("suffix", "commit", "advance")


def lines(rows):
    return ("\n".join(rows) + "\n").encode("ascii")


def require(condition, message="Unsupported source form"):
    if not condition:
        raise ValueError(message)


@dataclass(frozen=True)
class Plan:
    width: int
    limits: tuple
    selected: int
    entries: tuple

    def encode(self):
        rows = [f"(plan suffix 0 (prefix {self.width}))"]
        rows.extend(f"(slot {i} write 0 {limit})" for i, limit in enumerate(self.limits))
        rows.append(f"(site 0 {self.selected} {self.width} 2)")
        for i, entry in enumerate(self.entries):
            op = "suffix 0" if i == 0 else PHASES[i]
            rows.append(f"(entry {i} {entry} {op})")
        return lines(rows)


def lower(source):
    """Match all three definitions, allowing only the published variations."""
    header, *definitions, end = source.decode("ascii").split("\n")
    require(header == "(apace 0)" and len(definitions) == 3 and end == "")
    ids = []
    for definition in definitions:
        found = re.match(r"\(fn (@[a-f0-9]{32}) ", definition)
        require(found and (not ids or ids[-1] < found[1]))
        ids.append(found[1])
    require(TURN in ids and COMMIT in ids)
    resume = next(i for i in ids if i not in (TURN, COMMIT))
    entries = (TURN, COMMIT, resume)
    forms = [definitions[ids.index(i)] for i in entries]
    width = re.search(r"\(array u8 ([1-9][0-9]{0,2})\)", forms[0])
    require(width and int(width[1]) <= 104)
    n = int(width[1])
    effects = re.search(r"\(effects (.*)\) \(require ", forms[0])
    require(effects)
    slots = list(re.finditer(r"\((tx|audit) \(write ([1-9][0-9]{0,9})\)\)", effects[1]))
    require(" ".join(slot[0] for slot in slots) == effects[1])
    names = [slot[1] for slot in slots]
    limits = tuple(int(slot[2]) for slot in slots)
    require(len(set(names)) == len(names) and "tx" in names)
    selected = names.index("tx")
    require(limits[selected] >= n and max(limits) < 2**32)

    templates = SOURCE.decode("ascii").splitlines()[1:][::-1]
    templates[0] = templates[0].replace("(tx (write 6))", effects[1])
    templates[0] = templates[0].replace("(array u8 6)", f"(array u8 {n})")
    templates[0] = re.sub(r"\(use advance @[0-9a-f]+\)", f"(use advance {resume})", templates[0])
    for form, expected, entry in zip(forms, templates, entries):
        label = re.search(r"\(label [a-z_][a-z_0-9]*\)", form)
        require(label)
        expected = re.sub(r"@[0-9a-f]+", entry, expected, count=1)
        expected = re.sub(r"\(label [a-z_]+\)", label[0], expected, count=1)
        require(form == expected.replace("(u32 6)", f"(u32 {n})"))

    # Keep source positions out of the plan and the instruction layout.
    text = source.decode("ascii")
    starts = [text.index(form) for form in forms]
    origins = [text.index(slot[0], starts[0]) for slot in slots]
    return Plan(n, limits, selected, entries), starts, origins


def emit(plan):
    """Expand the instruction templates, then resolve relative branch targets."""
    pad = (plan.width + 3) // 4 * 4
    code = bytearray()
    labels = {}
    fixups = {}
    guards = [[], [], []]
    issue_return = None
    phase = None
    for line in (HERE / "x86_64.txt").read_text("ascii").splitlines():
        if not line:
            continue
        at = len(code)
        if line.isalpha():
            require(line not in labels, f"Duplicate label {line}")
            labels[line] = at
            if line in PHASES:
                phase = PHASES.index(line)
            continue
        for field in line.split():
            if field == "N":
                code.append(plan.width)
            elif field.startswith("P"):
                code.append(pad + int(field[1:] or 0))
            elif field == "domain":
                guards[phase].append(at)
                code.extend(struct.pack("<i", -len(code) - 4))
            elif re.fullmatch("[0-9a-f]+", field):
                code.extend(bytes.fromhex(field))
            else:
                fixups[len(code)] = field
                code.append(0)
        if phase == 0 and line == "c3" and issue_return is None:
            issue_return = at
    for pc, label in fixups.items():
        struct.pack_into("<b", code, pc, labels[label] - pc - 1)

    header = bytearray(struct.pack("<4s9I", b"APX\0", 1, 1, 2, len(code), plan.width,
                                   len(plan.limits), 1, 1, 0))
    for limit in plan.limits:
        header.extend(struct.pack("<II", 1, limit))
    site = len(header)
    header.extend(struct.pack("<II", plan.selected, plan.width))
    text = len(header) + 28 * len(plan.entries)
    offsets = [labels[name] for name in PHASES] + [len(code)]
    phases = []
    for i, entry in enumerate(plan.entries):
        workspace = pad + 24 if i == 0 else 20
        phases.append(f"(phase {i} {len(header)} {text + offsets[i]} "
                      f"{text + offsets[i + 1]} {workspace} 8)")
        header.extend(bytes.fromhex(entry[1:]))
        header.extend(struct.pack("<III", offsets[i], workspace, 8))
    branches = [[text + pc for pc in group] for group in guards]
    return bytes(header + code), site, text + issue_return, phases, branches


def rebuild(source):
    plan, starts, origins = lower(source)
    image, site, returned, phases, guards = emit(plan)
    data = plan.encode()
    text = source.decode("ascii")
    turn, _, resume = starts
    issue = text.index("(issue ", turn)
    continuation = text.index("(resume ", issue)
    report = [
        f"(apb 1 (source {reference(source)}) (turn {TURN}) (commit {COMMIT}) "
        "(lower suffix 0 reference) (emit service_x86_64 0 reference) (checks prefix 0))",
        f"(products (plan {reference(data)}) (image {reference(image)}))",
    ]
    report.extend(f"(slot {i} {pos} {40 + 8*i})" for i, pos in enumerate(origins))
    report.append(f"(issue 0 {issue} {continuation} {site} {returned})")
    report.extend(phases)
    for i, start in enumerate(starts):
        requirement = text.index("(require ", start)
        guarantee = text.index("(ensure ", start)
        branches = " ".join(map(str, guards[i]))
        report.append(f"(retain {i} {requirement} 67 {branches})")
        kind = ("suffix", "commit", "resume")[i]
        report.append(f"(omit {i} {guarantee} {kind}_result)")
        if i == 0:
            for operation in ("(write line", "(sub "):
                report.append(f"(inside 0 {text.index(operation, turn)} {guarantee})")
            report.append(f"(host 0 {text.index('(write line', issue)} write_range)")
            report.append(f"(omit 0 {text.index('(sub ', issue)} remaining)")
        elif i == 2:
            report.append(f"(omit 2 {text.index('(add ', resume)} checked_sum)")
    return lines(report), data, image


def expect_stage(expected, build, record, plan, image):
    report, lowered, emitted = build
    if report.partition(b"\n")[0] != record.partition(b"\n")[0]:
        stage = "recipe"
    elif lowered != plan:
        stage = "plan"
    elif emitted != image:
        stage = "image"
    elif report != record:
        stage = "record"
    else:
        stage = "reproduced"
    require(stage == expected, f"Expected {expected}, got {stage}")


def main():
    require(digest(SOURCE) == "h6161224840a3b047b9a457c3a5ccef5864573c1c717e9a0a3fc8b8a2411633ed",
            "Unexpected writer source")
    # Read the expected products only after the independent build.
    build = rebuild(SOURCE)
    record = (HERE / "writer.apb").read_bytes()
    plan = (HERE / "writer.plan").read_bytes()
    original = bytes.fromhex((HERE.parent / "service/writer.apx.hex").read_text("ascii"))
    expect_stage("reproduced", build, record, plan, original)
    for before, after in ((b" 306 315)", b" 315)"), (b" 32 8)", b" 36 8)"),
                          (b"(omit 2 328 checked_sum)\n", b""), (b"1820 48", b"1821 48")):
        expect_stage("record", build, record.replace(before, after), plan, original)

    renamed = rebuild(SOURCE.replace(b"(label flush_reply)", b"(label flush_output)"))
    expect_stage("recipe", renamed, record, plan, original)
    require(renamed[1:] == (plan, original), "A label changed the plan or image")

    _, wide, image = rebuild(SOURCE.replace(b"(tx (write 6))", b"(tx (write 8))"))
    require(wide == plan.replace(b"(slot 0 write 0 6)", b"(slot 0 write 0 8)"), "Wrong slot limit")
    require(image == original[:44] + b"\x08" + original[45:], "Wrong slot encoding")

    # Adding a slot moves the directory but leaves every instruction intact.
    audit = rebuild(SOURCE.replace(b"(effects ", b"(effects (audit (write 12)) "))
    report, slots, image = audit
    require(b"(site 0 1 6 2)" in slots.splitlines(), "Wrong site")
    require(b"(phase 0 64 158 200 32 8)" in report.splitlines(), "Wrong phase")
    require(image[40:64] == struct.pack("<6I", 1, 12, 1, 6, 1, 6), "Wrong two-slot layout")
    require(image[-191:] == original[-191:], "Extra slot changed the code")

    # Redirect to audit and refresh both digests. Reproduction must still fail.
    redirected = slots.replace(b"(site 0 1 6 2)", b"(site 0 0 6 2)")
    changed = image[:56] + b"\0" + image[57:]
    other = report.replace(digest(image).encode(), digest(changed).encode())
    expect_stage("image", audit, other, slots, changed)
    both = other.replace(digest(slots).encode(), digest(redirected).encode())
    expect_stage("plan", audit, both, redirected, changed)

    _, _, image = rebuild(SOURCE.replace(b"@70a3d", b"@71a3d"))
    require(image == original[:112] + b"\x71" + original[113:], "Wrong continuation ID")

    # Exercise every legal message width, including all padding transitions.
    for n in range(1, 105):
        source = SOURCE
        for kind in (b"array u8", b"u32", b"write"):
            source = source.replace(kind + b" 6)", kind + f" {n})".encode())
        report, _, image = rebuild(source)
        width = (n + 3) // 4 * 4 + 24
        require(f"(phase 0 56 150 192 {width} 8)".encode() in report.splitlines()
                and image[76] == width, f"Wrong workspace at width {n}")

    for before, after in (
        (b"(write 6)", b"(write 5)"),
        (b"(use advance @70", b"(use advance @71"),
        (b"(resume advance sent)", b"(resume advance (u32 0))"),
        (b"(pair cursor again)", b"(pair cursor complete)"),
        (b"(array u8 6)", b"(array u8 105)"),
        (b"(write 6)", b"(write 4294967296)"),
    ):
        try:
            lower(SOURCE.replace(before, after))
        except ValueError:
            continue
        raise ValueError(f"Accepted unsupported edit {after!r}")
    print("APB 1 reproduced the plan, 331-byte writer image and full check report.")


if __name__ == "__main__":
    main()
