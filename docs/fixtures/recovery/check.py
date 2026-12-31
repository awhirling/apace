#!/usr/bin/env python3
"""Test the writer's recovery rules on either side of a simulated restart."""

from pathlib import Path
import sys
from tempfile import TemporaryDirectory
from typing import NamedTuple

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from fixtures import ROOT, require

sys.path[:0] = [str(ROOT / name) for name in ("host-evidence", "provider-evidence", "adapter-evidence")]
from subjects import model, sources
from host_model import State, origins

TURN = "start return publish report claim commit"
DRAIN = "drain drain drain"


class Checkpoint(NamedTuple):
    ledger: tuple
    pc: int
    key: str
    data: tuple


class Receipt(NamedTuple):
    key: str
    data: tuple
    ownership: str
    reply: tuple


def checkpoint(state, key, data):
    if not state.pc:
        return Checkpoint(state.prior, 0, "", ())
    return Checkpoint(state.prior, state.pc, key, data)


class Store:
    """Assume an indivisible publication of the queue change and its receipt."""

    def __init__(self, writer):
        self.writer = writer
        self.receipts = {}

    def submit(self, state, key, data):
        if key in self.receipts:
            old = self.receipts[key]
            return state, old if old.data == data else "unknown"
        require(state.offer == data, "Durable intent differs from the offered data")
        state = self.writer.play(state, "publish")
        receipt = Receipt(key, data, "released", state.pending)
        self.receipts[key] = receipt
        return state, receipt

    def lookup(self, key, fenced, complete):
        if not fenced or not complete:
            return "unknown"
        return self.receipts.get(key, "never")


def restore(saved, answer):
    """Open, pending and recorded cuts only. The peer has drained the queue."""
    data = reply = ()
    extra = 0
    if saved.pc == 2:
        if answer == "never":
            data = saved.data
        elif (isinstance(answer, Receipt) and answer.key == saved.key
              and answer.data == saved.data and answer.ownership == "released"
              and answer.reply in ((0, n, 0, 0, 0) for n in (1, 2, 3))):
            reply = answer.reply
            extra = reply[1]
            if extra > saved.ledger[5]:
                return None
        else:
            return None
    elif saved.pc not in (0, 5):
        return None
    return State(saved.ledger, saved.pc, drained=saved.ledger[6] + extra,
                 offer=data, pending=reply)


def recover(store, saved, answer, observed, line):
    state = restore(saved, answer)
    # The peer transcript is available only to the observer, never to restore.
    require(state is not None and state.drained == observed, "Peer transcript after recovery")
    state.invariant()
    play = store.writer.play
    if state.pc == 2:
        key, data = saved.key, saved.data
        if answer == "never":
            state, answer = store.submit(state, key, data)
        require(store.submit(state, key, data) == (state, answer), "Duplicate submission")
        require(store.submit(state, key, ("wrong",)) == (state, "unknown"), "Conflicting submission")
        state = play(state, "report")
    if state.pc == 5:
        state = play(state, "duplicate claim commit")
    if state.head == line:
        state = play(state, TURN)
    state = play(state, DRAIN)
    require(state.head == line + 1 and not state.cursor and not state.held
            and state.spent == 6 * state.head == state.drained, "Unfinished head")


def guess(writer, offset, seen, skip):
    """Try a guessed suffix through the actual Apace queue on an empty stream."""
    stream = origins(0, seen)
    length = 3 - skip
    if length:
        q, reply = writer.provider(State().q, (87,) + origins(offset + skip, length))
        require(reply == (0, length, 0, 0, 0), "Retry failed")
        for _ in range(length):
            q, data = writer.provider(q, (68,))
            stream += data
    require((stream == origins(0, offset + 3)) == (offset + skip == seen), "Guessed suffix")
    return offset + skip - seen


def scenarios(writer):
    duplicates = omissions = recoveries = 0
    for line in (0, 1):
        surviving = None
        for progress in range(4):
            store = Store(writer)
            state = State()
            if line:
                for _ in range(2):
                    state = writer.play(state, TURN + " " + DRAIN)
            state = writer.play(state, TURN)
            state = writer.play(state, "drain " * progress + "start return")
            key = f"client/owner1/work{line}/attempt2"
            data = state.offer
            intent = checkpoint(state, key, data)
            if progress == 0:
                surviving = intent
            require(intent == surviving, "Host record reveals progress")
            # With zero free cells delay publication past the crash.
            if progress:
                state, _ = store.submit(state, key, data)
            state = writer.play(state, DRAIN)
            seen = state.drained
            offset = 6 * line + 3
            require(seen == offset + progress and checkpoint(state, key, data) == intent,
                    "Unexpected hidden progress")
            for skip in range(4):
                difference = guess(writer, offset, seen, skip)
                duplicates += difference < 0
                omissions += difference > 0
            for fenced, complete in ((True, False), (False, True)):
                require(restore(intent, store.lookup(key, fenced, complete)) is None,
                        "Accepted uncertain history")
            answer = store.lookup(key, True, True)
            if progress:
                for bad in (answer._replace(key="other" + key),
                            answer._replace(data=("wrong",)),
                            answer._replace(reply=(0, 4, 0, 0, 0)),
                            answer._replace(ownership="held")):
                    require(restore(intent, bad) is None, "Accepted mismatched receipt")
                state = writer.play(state, "report")
                recorded = checkpoint(state, key, data)
                state = writer.play(state, "claim commit")
                committed = checkpoint(state, key, data)
                recover(store, recorded, "unknown", seen, line)
                recover(store, committed, answer, seen, line)
                recoveries += 2
            recover(store, intent, answer, seen, line)
            recoveries += 1
    require((duplicates, omissions, recoveries) == (12, 12, 20), "Unexpected recovery totals")
    print("32 guesses produced 12 duplicates and 12 omissions. All 20 modeled recoveries passed.")


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        work = Path(directory)
        sources(work)
        scenarios(model(work))
