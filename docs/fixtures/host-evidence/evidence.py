"""Replay host attempts against the private domain computed by closure."""

import re

from host_model import DECISION, EVENTS, GROUPS, State


CLOSURE = re.compile(
    r"\(evidence 0 \(by \(closure 0 \(states ([1-9][0-9]{0,4})\) "
    r"\(cases((?: \([a-z]+ [1-9][0-9]{0,4}\))+)\)\)\)\)"
)
TRACE = re.compile(
    r"\(evidence 0 \(counterexample \(trace 0 \(events((?: [a-z_]+)+)\) "
    r"\(observed((?: (?:0|[1-9][0-9]{0,2})){10})\)\)\)\)"
)


def attempt(domain, line):
    match = CLOSURE.fullmatch(line)
    if not match or int(match[1]) != domain.stats[0]:
        return set()
    selected = set()
    last = -1
    for group, count in re.findall(r"\(([a-z]+) ([0-9]+)\)", match[2]):
        if group not in GROUPS or GROUPS.index(group) <= last:
            return set()
        last = GROUPS.index(group)
        if int(count) == domain.counts[group]:
            selected.add(group)
    return selected


def witness(model, match):
    events = match[1].split()
    observed = tuple(map(int, match[2].split()))
    if len(events) > 64 or max(observed) > 255:
        return None
    state = State()
    for i, event in enumerate(events, start=1):
        if event not in EVENTS:
            return None
        step = model.transition(state, event)
        if step is None:
            return None
        state, request, wanted = step
        if not request:
            continue
        actual = model.host_step(request)
        if actual != wanted:
            if i == len(events) and actual == observed:
                return event
            return None
    return None


def evidence(model, domain, header, files):
    if len(files) > 16:
        raise ValueError("At most 16 APV 4 files")
    selected = set()
    refuted = set()
    counter = None
    for data in files:
        if len(data) > 4096 or not re.fullmatch(rb"[ -~]+\n[ -~]+\n", data):
            continue
        first, line = data.decode("ascii").splitlines()
        if first != header:
            continue
        trace = TRACE.fullmatch(line)
        if trace:
            event = witness(model, trace)
            if event:
                refuted.add(DECISION[event])
                if counter is None:
                    counter = f"refuted {len(trace[1].split())} {event}"
        else:
            selected.update(attempt(domain, line))

    # Counts select entire groups. Only the reference traversal sets the bounds.
    for frame, wanted in domain.answers.items():
        group = GROUPS[frame[10]]
        if group in selected and model.host_step(frame) != wanted:
            selected.remove(group)
    if selected & refuted:
        return "conflict"
    if counter:
        return counter
    total = len(domain.answers)
    covered = sum(domain.counts[g] for g in selected)
    for group in GROUPS:
        if group not in selected:
            return f"unknown {covered}/{total} {group}"
    return f"established {covered}/{total}"
