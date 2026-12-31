"""Read bounded APV 2 files. A malformed file contributes no attempts."""

import re
from collections import Counter

from queue_model import ARM, CLOSE, CONSUME, DRAIN, KEYS, REJECT, WRITE, Origins, Trace, observe, rows


COMMANDS = {"write": WRITE, "drain": DRAIN, "close": CLOSE, "arm": ARM, "consume": CONSUME}
BYTE = r"(?:0|[1-9][0-9]?|1[0-9][0-9]|2[0-4][0-9]|25[0-5])"
RECORD = re.compile(r"\(evidence 0 \(for \(([^()]+)\)\) (.+)\)")
ORIGINS = re.compile(
    r"\(by \(origins 0 \(queue (prior|tail)((?: b[0-5]){0,3})\) "
    r"\(watch (stay|due|notify|check|clear)\) "
    rf"\(reply((?: (?:first|{BYTE})){{0,5}})\)\)\)"
)
EVENT = rf"\((?:write(?: {BYTE}){{1,6}}|drain|close|arm|consume)\)"
TRACE = re.compile(
    rf"\(counterexample \(trace 0 \(events((?: {EVENT}){{1,16}})\) "
    rf"\(returned((?: {BYTE}){{7,12}})\)\)\)"
)


def attempt(text):
    if text == "(by (reject 0))":
        return REJECT
    match = ORIGINS.fullmatch(text)
    if match:
        base, inputs, update, reply = match.groups()
        positions = tuple(int(origin[1:]) for origin in inputs.split())
        terms = tuple(t if t == "first" else int(t) for t in reply.split())
        return Origins(base, positions, update, terms)
    match = TRACE.fullmatch(text)
    if match:
        events = []
        for event in match[1][2:-1].split(") ("):
            cmd, *data = event.split()
            events.append((COMMANDS[cmd], *map(int, data)))
        return Trace(tuple(events), tuple(map(int, match[2].split())))
    return None


def parse(data, header):
    if len(data) > 4096 or not data.endswith(b"\n") or re.search(rb"[^\n -~]", data):
        return {}
    first, *lines = data.decode("ascii").splitlines()
    if first != header or len(lines) > len(KEYS):
        return {}
    attempts = {}
    last = -1
    for line in lines:
        record = RECORD.fullmatch(line)
        if not record or record[1] not in KEYS or KEYS.index(record[1]) <= last:
            return {}
        last = KEYS.index(record[1])
        result = attempt(record[2])
        if result is None:
            return {}
        attempts[record[1]] = result
    return attempts


def replay(program, entry, digest, files):
    if len(files) > 16:
        raise ValueError("Too many APV files")
    header = f"(apv 2 (source {digest}) (entry {entry}) (model queue_write 0))"
    proposals = {key: set() for key in KEYS}
    refuted = set()
    for data in files:
        for key, proof in parse(data, header).items():
            if isinstance(proof, Trace):
                if proof.refutes(key, lambda frame: program.run(entry, frame)):
                    refuted.add(key)
            else:
                proposals[key].add(proof)

    # Retain only proposals that fit every row for their key. A successful
    # origin prediction also needs the actual source to match the model.
    counts = Counter()
    for frame, key, expected in rows():
        counts[key] += 1
        if not proposals[key]:
            continue
        actual, _ = observe(program.run(entry, frame))
        if actual != expected:
            proposals[key].clear()
        else:
            proposals[key] = {
                rule for rule in proposals[key]
                if (REJECT if rule == REJECT else rule.predict(frame)) == expected
            }
    if tuple(counts[k] for k in KEYS) != (24, 18, 12, 18, 72, 54, 18, 72, 24, 21, 387, 2108):
        raise ValueError("Unexpected queue model row counts")

    if any(proposals[k] for k in refuted):
        return "conflict"
    if refuted:
        return "refuted " + next(k for k in KEYS if k in refuted)
    covered = sum(counts[k] for k in KEYS if proposals[k])
    for key in KEYS:
        if not proposals[key]:
            return f"unknown {covered}/2828 {key}"
    return f"established {covered}/2828"
