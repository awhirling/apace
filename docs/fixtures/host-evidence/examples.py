"""Focused paths through the same host graph."""

from adapter_model import PHASES
from host_model import State, insist


def examples(model):
    def check(commands, summary):
        nonlocal state
        state = model.play(state, commands)
        ledger = " ".join(map(str, state.prior))
        actual = f"{ledger} | {PHASES[state.pc]} | {state.drained} {state.q[1]} {state.q[3]}"
        insist(actual == summary, actual)

    state = State()
    turn = "start publish report return claim commit"
    empty = "drain drain drain"
    check("start publish pause move timeout return", "1 1 0 0 0 6 0 0 0 | pending | 0 3 0")
    check("report duplicate move", "1 1 0 0 0 0 3 1 3 | recorded | 0 3 0")
    check("claim commit unfit reopen", "1 0 0 0 3 0 3 0 0 | open | 0 3 0")
    check("start publish drain report claim", "1 0 0 0 3 0 3 2 0 | inline_wait | 1 2 3")
    check("return claim commit pause move", "2 0 0 0 3 0 3 0 0 | parked | 1 2 3")
    check("stale_wake start wake other_start", "2 0 0 0 3 0 3 0 0 | open | 1 2 0")
    check(f"{turn} {empty}", "2 0 0 0 4 0 4 0 0 | open | 4 0 0")
    check("start publish drain drain", "2 0 0 0 4 2 4 0 0 | entering | 6 0 0")
    check("return report claim commit", "2 0 0 1 0 0 6 0 0 | open | 6 0 0")
    check(f"{turn} {empty} {turn} {empty}", "2 0 0 2 0 0 12 0 0 | open | 12 0 0")

    state = State()
    check("start revoke publish return report claim commit", "1 0 1 0 3 0 3 0 0 | open | 0 3 0")
    check("start return claim commit", "1 0 1 0 3 0 3 0 0 | failed | 0 3 0")
    state = State()
    check(f"{turn} start publish report close wake", "1 0 0 0 3 0 3 2 0 | inline | 0 3 0")
    check(f"return claim commit {turn} {empty}", "1 0 0 0 3 0 3 0 0 | failed | 3 0 0")
