"""Check proposed APV 3 simulations and replay observable counterexamples."""

import re

from adapter_model import ENTRY, PHASES, SIMPLE, commands, implementation, lanes, reference

SIMULATION = re.compile(
    r"\(evidence 0 \(by \(simulation 0 \(states((?: (?:[0-9]|1[01])){12})\)"
    r" \(check((?: [a-z_]+){1,12})\)\)\)\)"
)
BYTE = r"(?:0|[1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-5])"
EVENT = (
    rf"\((?:submit [0-5](?: {BYTE}){{6}}|report(?: [01]){{4}}(?: {BYTE}){{0,6}}"
    rf"|wake(?: [01]){{3}}|{'|'.join(SIMPLE)})\)"
)
TRACE = re.compile(
    rf"\(evidence 0 \(counterexample \(trace 0 \(events((?: {EVENT}){{1,16}})\)"
    rf" \(observed((?: {BYTE}){{9}})\)\)\)\)"
)

# The reference determines the domain even when there is no evidence.
ROWS = {phase: [(cmd, *reference(phase, cmd)) for cmd in commands(phase)] for phase in PHASES}
TOTAL = sum(map(len, ROWS.values()))
if TOTAL != 1800:
    raise ValueError("Incomplete callback obligations")


def simulation(match, attempts):
    codes = tuple(map(int, match[1].split()))
    if codes[0] != 0 or len(set(codes)) != 12:
        return
    phases = match[2].split()
    if phases != [phase for phase in PHASES if phase in phases]:
        return
    # Different proposals may combine only under the same state mapping.
    attempts.setdefault(codes, set()).update(phases)


def coverage(program, codes, phases):
    mapping = dict(zip(PHASES, codes))
    covered = 0
    for phase in phases:
        for command, successor, expected in ROWS[phase]:
            if implementation(program, mapping[phase], command) != (mapping[successor], expected):
                break
        else:
            covered += len(ROWS[phase])
    return covered


def command_for(event, values):
    if event == "submit":
        return (0, values[0], 0, 0, 0, 0, 0, *values[1:])
    if event == "report":
        return (3, 0, *values[:4], len(values) - 4, *lanes())
    if event == "wake":
        return (5, 0, *values, 0, 0, *lanes())
    return (SIMPLE[event],) + (0,) * 12


def witness(program, match):
    events = re.findall(r"\(([^()]+)\)", match[1])
    claimed = tuple(map(int, match[2].split()))
    phase, code, held = "open", 0, 0
    for index, item in enumerate(events, 1):
        event, *fields = item.split()
        values = tuple(map(int, fields))
        command = command_for(event, values)
        while True:
            phase, expected = reference(phase, command)
            result = implementation(program, code, command)
            if result is None:
                return None
            code, observed = result
            if observed != expected:
                if index == len(events) and observed == claimed:
                    return f"refuted {index} {event}"
                return None
            if expected[0] != 2:
                break
            # Both machines authorized inspection. Derive the decoder frame
            # from the real hold and reply, never from a proposed phase map.
            data = values[4:]
            command = (4, held, 0, 0, 0, 0, len(data), *lanes(data))
        if expected[0] == 1:
            held = 6 - values[0]
        elif expected[0] == 3:
            held = 0
    return None


def replay(program, digest, *files):
    if len(files) > 16:
        raise ValueError("Too many APV 3 files")
    header = f"(apv 3 (source {digest}) (entry {ENTRY}) (model callback_write 0))"
    attempts = {}
    counter = None
    for data in files:
        if len(data) > 4096 or not re.fullmatch(rb"[ -~]+\n[ -~]+\n", data):
            continue
        first, second = data.decode("ascii").splitlines()
        if first != header:
            continue
        proposal = SIMULATION.fullmatch(second)
        if proposal:
            simulation(proposal, attempts)
        trace = TRACE.fullmatch(second)
        if trace and not counter:
            counter = witness(program, trace)

    best = max((coverage(program, codes, phases) for codes, phases in attempts.items()), default=0)
    if counter:
        return "conflict" if best == TOTAL else counter
    status = "established" if best == TOTAL else "unknown"
    return f"{status} {best}/{TOTAL}"
