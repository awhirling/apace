"""Enumerate all reachable reference states before considering any APV 4."""

from collections import Counter
from typing import NamedTuple

from host_model import EVENTS, GROUPS, State, insist


class Domain(NamedTuple):
    stats: tuple
    counts: Counter
    answers: dict


def closure(model):
    initial = State()
    initial.invariant()
    graph = [initial]
    visited = {initial}
    answers = {}
    counts = Counter()
    edges = calls = 0
    # Breadth-first order fixes the host frame order for native replay.
    for state in graph:
        for event in EVENTS:
            step = model.transition(state, event)
            if step is None:
                continue
            after, request, wanted = step
            edges += 1
            if after not in visited:
                if len(graph) >= 20000:
                    raise ValueError("unknown: closure state budget")
                after.invariant()
                visited.add(after)
                graph.append(after)
            if not request:
                continue
            calls += 1
            if request in answers:
                insist(answers[request] == wanted, "ambiguous request")
                continue
            if len(answers) >= 40000:
                raise ValueError("unknown: closure request budget")
            answers[request] = wanted
            counts[GROUPS[request[10]]] += 1
    return Domain((len(graph), edges, calls, len(answers)), counts, answers)
