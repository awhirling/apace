#!/usr/bin/env python3
"""Replay APV 1 against the fixed writer, treating APX instructions as data."""

import re
import struct
import sys
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from fixtures import digest

SOURCE = "h6161224840a3b047b9a457c3a5ccef5864573c1c717e9a0a3fc8b8a2411633ed"
ENTRIES = ("be1846a3ca87418fb34ed07cef5ed514", "8a8c2c5849bd4b688d9cd2aa03a8c697",
           "70a3d476cf704d909f3546336d13a7cb")
STARTS = (10, 52, 160, 191)
WIDTHS = (32, 20, 20)
MOD = 2**32
KEYS = ("turn issue", "turn done", "resume 0", "commit partial", "commit final",
        "commit blocked", "commit closed", "commit denied", "commit idle")


class Rejected(Exception):
    """A replay for which no evidence decision can be made."""


def require(condition, reason="unsupported"):
    if not condition:
        raise Rejected(reason)


def decode(image):
    """Validate the complete directory and decode the supported leaf instructions."""
    require(len(image) == 331 and struct.unpack_from("<4s13I", image) ==
            (b"APX\0", 1, 1, 2, 191, 6, 1, 1, 1, 0, 1, 6, 0, 6), "binding")
    for i, entry in enumerate(ENTRIES):
        row = struct.unpack_from("<16sIII", image, 56 + 28*i)
        require(row == (bytes.fromhex(entry), STARTS[i], WIDTHS[i], 8), "binding")
    text = image[140:]
    require(text[:10] == b"\x0f\x0b" * 5, "binding")

    # Each branch must target an instruction in its own phase or the domain trap.
    instructions = {}
    targets = {}
    for phase in range(3):
        pc, end = STARTS[phase:phase + 2]
        while pc < end:
            op = text[pc]
            d = text[pc + 1] if pc + 1 < end else None
            if op == 0xc3:                                      # ret
                size = 1
            elif op == 0x74:                                    # je rel8
                size = 2
            elif op == 0x0f and d in (0x82, 0x85, 0x86, 0x87):  # jb/jne/jbe/ja rel32
                size = 6
            elif op == 0xb9:                                    # mov ecx, imm32
                size = 5
            elif (op, d) in ((0x39, 0xc8), (0x85, 0xd2), (0x29, 0xc1)):
                size = 2                                        # cmp, test, sub
            elif op == 0x83 and d in (0xf8, 0xf9, 0xfa):         # cmp reg, imm8
                size = 3
            elif ((op == 0x8b and d in (0x45, 0x4d, 0x55)) or
                  (op == 0x89 and d in (0x45, 0x4d)) or
                  (op in (0x03, 0xc7) and d == 0x45)):           # frame access
                size = 7 if op == 0xc7 else 3
            else:
                raise Rejected("unsupported")
            require(pc + size <= end)
            if op in (0x74, 0x0f):
                offset = text[pc + 1:pc + 2] if op == 0x74 else text[pc + 2:pc + 6]
                targets[pc] = pc + size + int.from_bytes(offset, "little", signed=True)
            instructions[pc] = (phase, text[pc:pc + size])
            pc += size
    for pc, target in targets.items():
        require(target == 0 or (target in instructions and instructions[target][0] == instructions[pc][0]))
    return instructions, targets


@dataclass(frozen=True)
class Observation:
    trace: tuple
    words: tuple
    workspace: int
    stack: int = 8


def run(program, phase, x, y, z):
    """Only defined registers and flags can be read. Never inspect message bytes."""
    instructions, targets = program
    memory = [x, y, z] + [0] * (WIDTHS[phase] // 4 - 3)
    reg = {}  # 0 = eax, 1 = ecx, 2 = edx
    carry = zero = None
    trace = []
    peak = 0
    pc = STARTS[phase]
    for _ in range(64):
        require(pc in instructions and instructions[pc][0] == phase)
        data = instructions[pc][1]
        op = data[0]
        if op == 0xc3:
            return Observation(tuple(trace), tuple(memory[3:]), peak)
        d = data[1]
        if pc in targets:
            require(zero is not None and carry is not None)
            taken = zero if op == 0x74 else {
                0x82: carry, 0x85: not zero, 0x86: carry or zero, 0x87: not carry and not zero
            }[d]
            pc = targets[pc] if taken else pc + len(data)
            trace.append(pc)
            continue
        if op in (0x8b, 0x89, 0x03, 0xc7):
            addr = int.from_bytes(data[2:3], "little", signed=True)
            require(0 <= addr <= WIDTHS[phase] - 4 and addr % 4 == 0)
            require(phase != 0 or addr >= 8)
            peak = max(peak, addr + 4)
            slot = addr // 4
            index = (d - 0x45) // 8
            if op == 0x8b:
                reg[index] = memory[slot]
            elif op == 0x03:
                require(0 in reg)
                total = reg[0] + memory[slot]
                reg[0] = total % MOD
                carry, zero = total >= MOD, reg[0] == 0
            else:
                require(addr >= 12 and (op == 0xc7 or index in reg))
                memory[slot] = reg[index] if op == 0x89 else int.from_bytes(data[3:], "little")
        elif op == 0xb9:
            reg[1] = int.from_bytes(data[1:], "little")
        elif op == 0x83:
            index = d - 0xf8
            require(index in reg)
            immediate = int.from_bytes(data[2:], "little", signed=True) % MOD
            carry, zero = reg[index] < immediate, reg[index] == immediate
        elif op == 0x85:
            require(2 in reg)
            carry, zero = False, reg[2] == 0
        else:
            require(0 in reg and 1 in reg)
            zero = reg[0] == reg[1]
            if op == 0x39:
                carry = reg[0] < reg[1]
            else:
                carry = reg[1] < reg[0]
                reg[1] = (reg[1] - reg[0]) % MOD
        pc += len(data)
    raise Rejected("unsupported")


def number(token):
    require(re.fullmatch(r"0|[1-9][0-9]{0,9}", token) and int(token) < MOD, "malformed")
    return int(token)


@dataclass(frozen=True)
class Witness:
    cursor: int
    reply: str
    words: tuple


def parse(line):
    match = re.fullmatch(r"\(evidence 0 \(for \(([a-z0-9 ]+)\)\) (.*)\)", line)
    require(match and match[1] in KEYS, "malformed")
    key, attempt = match.groups()
    turn = key.startswith("turn ")
    arity = 5 if turn else 2
    path = re.fullmatch(
        r"\(by \(path 0 \(next ((?:[0-9]+ ){0,64})host\) \(words ([a-z0-9 ]+)\) "
        r"\(workspace ([0-9]+)\) \(stack ([0-9]+)\)\)\)", attempt)
    if path:
        trace = tuple(map(number, path[1].split()))
        allowed = ("s", "left") if turn else ("s", "left", "r", "status")
        terms = tuple(t if t in allowed else number(t) for t in path[2].split(" "))
        require(len(terms) == arity, "malformed")
        return key, Observation(trace, terms, number(path[3]), number(path[4]))

    witness = re.fullmatch(
        r"\(counterexample \(witness 0 \(message ([0-9 ]+)\) \(cursor ([0-9]+)\) "
        r"\(reply (none|blocked|closed|denied|advanced [0-9]+)\) \(words ([0-9 ]+)\)\)\)", attempt)
    require(witness, "malformed")
    message = tuple(map(number, witness[1].split(" ")))
    require(len(message) == 6 and max(message) < 256, "malformed")
    reply = witness[3]
    if reply.startswith("advanced "):
        number(reply.split()[1])
    words = tuple(map(number, witness[4].split(" ")))
    require(len(words) == arity, "malformed")
    return key, Witness(number(witness[2]), reply, words)


def attempts(image, files):
    header = (f"(apv 1 (source {SOURCE}) (image {digest(image)}) (turn @{ENTRIES[0]}) "
              f"(commit @{ENTRIES[1]}) (model prefix_x86_64 0))")
    require(1 <= len(files) <= 16, "malformed")
    require(all(len(f) <= 4096 and f.endswith(b"\n") for f in files), "malformed")
    result = {key: [] for key in KEYS}
    for file in files:
        first, *rows = file[:-1].decode("ascii").split("\n")
        require(first == header, "subject")
        last = -1
        for row in rows:
            key, attempt = parse(row)
            require(KEYS.index(key) > last, "malformed")
            last = KEYS.index(key)
            result[key].append(attempt)
    return result


def cover(program, proofs):
    # Derive group sizes before any observation. A disagreement stops that
    # interaction before the host could supply an answer or pass it to commit.
    required = Counter({"turn done": 1, "commit idle": 1})
    for s in range(6):
        required["turn issue"] += 1
        required["resume 0"] += 6 - s + 3
        required["commit partial"] += 6 - s - 1
        for key in KEYS[4:8]:
            required[key] += 1

    passed = Counter()
    refuted = None

    def check(key, got, want, s, reply="none", progress=0, status=0):
        nonlocal refuted
        bindings = {"s": s, "left": 6 - s, "r": s + progress, "status": status}
        for i, attempt in enumerate(proofs[key]):
            if isinstance(attempt, Witness):
                if got.words != want and attempt == Witness(s, reply, got.words):
                    refuted = key
            else:
                words = tuple(bindings.get(t, t) for t in attempt.words)
                predicted = Observation(attempt.trace, words, attempt.workspace, attempt.stack)
                if got == predicted and got.words == want:
                    passed[key, i] += 1
        return got.words == want

    for s in range(6):
        if not check("turn issue", run(program, 0, 0, 0, s), (1, 0, s, 6 - s, s), s):
            continue
        answers = [(p, 1, f"advanced {p}") for p in range(1, 7 - s)]
        answers.extend(((0, 2, "blocked"), (0, 3, "closed"), (0, 4, "denied")))
        for p, status, reply in answers:
            r = s + p
            resumed = run(program, 2, s, status, p)
            if not check("resume 0", resumed, (r, status), s, reply, p, status):
                continue
            kind = ("final" if r == 6 else "partial") if status == 1 else reply
            want = (0, 0) if r == 6 else (r, 1 if status <= 2 else 2)
            check("commit " + kind, run(program, 1, s, *resumed.words), want, s, reply, p, status)
    if check("turn done", run(program, 0, 0, 0, 6), (0, 6, 0, 0, 0), 6):
        check("commit idle", run(program, 1, 6, 6, 0), (0, 0), 6)

    if refuted:
        return "refuted " + refuted
    # Combine independently checked groups only. Two partial attempts cannot
    # complete one group or count the same answer twice.
    established = {key for (key, _), count in passed.items() if count == required[key]}
    total = int({"turn done", "commit idle"} <= established)
    if {"turn issue", "resume 0"} <= established:
        total += sum(required[key] for key in KEYS[3:8] if key in established)
    decision = "established" if total == 40 else "unknown"
    return f"{decision} {total}/40"


def replay(image, *files):
    try:
        proofs = attempts(image, files)
        return cover(decode(image), proofs)
    except UnicodeDecodeError:
        return "malformed"
    except Rejected as error:
        return str(error)


def expect(expected, image, *files):
    actual = replay(image, *files)
    if actual != expected:
        raise ValueError(f"Expected {expected}, got {actual}")


def main():
    # Select the subject independently. No plan, emitter or build record is read.
    source = (HERE.parent / "service-build/writer.apace").read_bytes()
    base = bytes.fromhex((HERE.parent / "service/writer.apx.hex").read_text("ascii"))
    require(digest(source) == SOURCE, "Unexpected writer source")
    require(digest(base) == "ha0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34",
            "Unexpected writer image")
    proof = (HERE / "writer.apv").read_bytes()
    expect("established 40/40", base, proof)

    header, *rows = proof.splitlines(keepends=True)
    denied, = (row for row in rows if b"(commit denied)" in row)
    rest = proof.replace(denied, b"")
    expect("unknown 34/40", base, rest)
    expect("unknown 34/40", base, rest, rest)
    expect("established 40/40", base, rest, header + denied)
    expect("unknown 0/40", base, header)

    # A proposed successor, result or resource bound cannot direct execution.
    expect("unknown 1/40", base, proof.replace(b"next 22 24", b"next 22 48"))
    bad = proof.replace(b"words r status", b"words r 1")
    expect("unknown 1/40", base, bad)
    expect("established 40/40", base, bad, proof)
    def alter(key, before, after):
        row, = (line for line in rows if b"(" + key + b")" in line)
        return proof.replace(row, row.replace(before, after))

    expect("unknown 25/40", base, alter(b"commit partial", b"workspace 20", b"workspace 12"))
    expect("unknown 39/40", base, alter(b"turn done", b"stack 8", b"stack 0"))
    expect("malformed", base, proof.replace(denied, denied * 2))
    expect("malformed", base, proof.replace(b"(resume 0)", b"(resume 00)"))
    expect("malformed", base, proof.rstrip(b"\n"))
    expect("malformed", base, proof.replace(b"words 1 0 s", b"words 1 0 r"))

    def rebound(image):
        return proof.replace(digest(base).encode(), digest(image).encode())

    # Even evidence for the right image cannot reinterpret the directory,
    # inspect an arbitrary message byte or branch into an instruction.
    for offset, replacement, verdict in (
        (44, 7, "binding"), (152, 0, "unsupported"), (163, 1, "unsupported"),
    ):
        changed = base[:offset] + bytes([replacement]) + base[offset + 1:]
        expect(verdict, changed, rebound(changed))

    def edit(name, offset, replacement, key):
        image = base[:offset] + bytes([replacement]) + base[offset + 1:]
        witness = (HERE / (name + ".apv")).read_bytes()
        expect("subject", image, proof)
        expect("subject", base, witness)
        expect("refuted " + key, image, witness)
        return image, witness

    edit("short", 175, 5, "turn issue")
    status, wrong = edit("status", 326, 8, "resume 0")
    complete, kept = edit("complete", 288, 0, "commit final")
    expect("unknown 0/40", status, wrong.replace(b"advanced 2", b"advanced 1").replace(b"5 2", b"4 1"))
    expect("unknown 0/40", status, wrong.replace(b"advanced 2", b"advanced 4").replace(b"5 2", b"7 4"))
    expect("unknown 0/40", complete, kept.replace(b"words 6 1", b"words 6 2"))

    # Falling through on carry agrees on every legal reply. The interaction
    # proof does not establish guard enforcement for out-of-domain calls.
    carry = base[:308] + bytes(4) + base[312:]
    expect("subject", carry, proof)
    expect("established 40/40", carry, rebound(carry))
    print("APV 1 writer replay passed 40 cases, partial coverage and three counterexamples.")


if __name__ == "__main__":
    main()
