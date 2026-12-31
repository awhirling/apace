"""Reference composition of the writer, callback adapter and physical queue."""

from typing import NamedTuple

from adapter_model import PHASES, implementation, lanes, reference
from source import Program


GROUPS = ("start", "report", "commit", "pause", "reopen", "move", "revoke", "claim", "wake")
EVENTS = (
    "start", "publish", "return", "report", "claim", "commit", "pause", "move", "unfit",
    "reopen", "revoke", "drain", "close", "wake", "timeout", "stale_report", "duplicate",
    "stale_wake", "other_start", "other_claim", "other_commit", "other_pause", "other_move",
    "other_unfit", "other_reopen", "other_revoke",
)
DECISION = {name: name for name in GROUPS}
DECISION.update(unfit="move", stale_report="report", duplicate="report", stale_wake="wake")
DECISION.update({e: DECISION[e[6:]] for e in EVENTS if e.startswith("other_")})


def insist(ok, what):
    if not ok:
        raise ValueError(f"Broken composition at {what}")


def origins(first, n):
    return tuple(f"m{i}" for i in range(first, first + n))


class State(NamedTuple):
    prior: tuple = (1, 0, 0, 0, 0, 0, 0, 0, 0)
    pc: int = 0
    q: tuple = (0,) * 7
    drained: int = 0
    offer: tuple = ()
    pending: tuple = ()

    @property
    def head(self):
        return self.prior[3]

    @property
    def cursor(self):
        return self.prior[4]

    @property
    def held(self):
        return self.prior[5]

    @property
    def spent(self):
        return self.prior[6]

    @property
    def status(self):
        return self.prior[7]

    def invariant(self):
        """Account for bytes drained even before the host receives the report."""
        _, _, _, head, cursor, held, spent, status, progress = self.prior
        front, size, closed, watch, *cells = self.q
        active = self.pc in (1, 2)
        watching = self.pc in (4, 6, 8, 9)
        insist(head <= 2 and cursor < 6 and (head < 2 or not (cursor or self.pc)), "backlog")
        insist(spent == 6 * head + cursor + progress and held + spent <= 12, "quota")
        insist(held == (6 - cursor if active else 0), "hold")
        insist(bool(self.offer) + bool(self.pending) == active, "pending place")
        if self.offer:
            insist(self.offer == origins(spent, held), "pinned suffix")
        insist(bool(status) == (3 <= self.pc <= 8) and bool(progress) == (status == 1), "completion")
        insist(not watching or status == 2 or self.pc == 9, "watch owner")
        expected = 1 if self.pending == (1,) else 0
        if watching:
            expected = 3 if closed or size < 3 else 2
        insist(watch == expected, "watch")
        published = self.pending[1] if self.pending and self.pending[0] == 0 else 0
        insist(published <= held and size <= 3 and self.drained + size == spent + published, "publication")
        for i in range(size):
            insist(cells[(front + i) % 3] == f"m{self.drained + i}", "destination byte")


class Worker:
    """Keep each distinct call for the independent native comparison."""

    def __init__(self, path, entry):
        self.program = Program(path.read_bytes())
        self.entry = entry
        self.calls = {}

    def run(self, entry, frame):
        insist(entry == self.entry, "worker entry")
        if frame not in self.calls:
            self.calls[frame] = self.program.run(entry, frame)
        return self.calls[frame]


class Model:
    def __init__(self, host_path, adapter_path, queue_path, host_id, adapter_id, queue_id):
        self.host = Worker(host_path, host_id)
        self.adapter = Worker(adapter_path, adapter_id)
        self.queue = Worker(queue_path, queue_id)

    def host_step(self, frame):
        result = self.host.run(self.host.entry, frame)
        if result is None:
            return None
        status, words, length = result
        if status == 0 and length == 10 and len(words) == 14:
            return words[:10]
        return None

    def provider(self, q, command):
        result = self.queue.run(self.queue.entry, q + command)
        insist(result is not None, "queue evaluation")
        status, words, length = result
        insist(status == 0 and 7 <= length <= 12, "queue command")
        return words[:7], words[7:length]

    def control(self, pc, command, action):
        successor, expected = reference(PHASES[pc], command)
        result = implementation(self.adapter, pc, command)
        insist(result == (PHASES.index(successor), expected), "adapter step")
        insist(expected == action + lanes(), "adapter action")
        return result[0]

    def simple(self, pc, event, action=0):
        return self.control(pc, (event,) + (0,) * 12, (action, 0, 0))

    def transition(self, state, event):
        """Return the reference successor and optional host call, or None if disabled."""
        prior, pc, q, drained, offer, pending = state
        owner, paused, revoked, head, cursor, held, spent, status, progress = prior
        # Bridge-only events change the composition without calling the host.
        if event == "drain":
            q, out = self.provider(q, (68,))
            if out:
                insist(out == (f"m{drained}",), "drain")
                drained += 1
        elif event == "close":
            q, _ = self.provider(q, (67,))
        elif event == "return":
            if pc not in (1, 3, 4):
                return None
            pc = self.simple(pc, 2)
        elif event == "timeout":
            pc = self.simple(pc, 10)
        elif event == "publish":
            if not offer:
                return None
            q, pending = self.provider(q, (87,) + offer)
            offer = ()
        else:
            decision = DECISION[event]
            arg = aux = action = 0
            who = 3 - owner if event.startswith("other_") else owner
            if decision == "report":
                who = 0
                if event == "report":
                    if not pending:
                        return None
                    n = len(pending)
                    arg = status = pending[0] + 1
                    aux = progress = pending[1] if status == 1 else 0
                    pc = self.control(pc, (3, 0, 1, 1, 1, 1, n) + lanes(), (2, 0, n))
                    command = (4, held, 0, 0, 0, 0, n) + lanes(pending)
                    pc = self.control(pc, command, (3, status, progress))
                    spent += progress
                    held, pending = 0, ()
                    action = 3
                    if status == 2:
                        q, _ = self.provider(q, (65,))
                        action = 4
                elif event == "duplicate":
                    if status in (0, 4):
                        return None
                    n = 5 if status == 1 else 1
                    pc = self.control(pc, (3, 0, 1, 1, 1, 1, n) + lanes(), (0, 0, 0))
                else:
                    pc = self.control(pc, (3, 0, 1, 1, 0, 1, 5) + lanes(), (0, 0, 0))
            elif decision == "wake":
                who = 0
                if event == "wake":
                    if q[3] != 3:
                        return None
                    pc = self.control(pc, (5, 0, 1, 1, 1, 0, 0) + lanes(), (6, 0, 0))
                    q, _ = self.provider(q, (78,))
                    arg, action = 1, 9
                else:
                    pc = self.control(pc, (5, 0, 1, 1, 0, 0, 0) + lanes(), (0, 0, 0))
            elif decision == "move":
                arg = int(not event.endswith("unfit"))
                if who == owner == 1 and paused and not revoked and arg and pc in (0, 9):
                    pc = self.simple(pc, 9, 7)
                    owner, paused, action = 2, 0, 8
            elif who == owner:
                if decision == "start" and pc == 0 and not paused and head < 2:
                    if revoked:
                        pc = self.control(pc, (1,) + (0,) * 12, (3, 4, 0))
                        status, action = 4, 2
                    else:
                        # APV 1 gives site zero, this range and a copy of cursor.
                        held = 6 - cursor
                        offer = origins(spent, held)
                        cmd = (0, cursor, 0, 0, 0, 0, 0) + origins(6 * head, 6)
                        result = implementation(self.adapter, pc, cmd)
                        insist(result == (1, (1, 0, held) + lanes(offer)), "send")
                        pc, action = 1, 1
                elif decision == "claim" and pc in (5, 6):
                    pc, action = self.simple(pc, 6, 5), 5
                elif decision == "commit" and pc in (7, 8):
                    # APV 1 resume consumed the saved cursor and reply.
                    end = cursor + progress
                    if end == 6:
                        head += 1
                    else:
                        arg, aux = end, 1 if status <= 2 else 2
                    cursor, status, progress = arg, 0, 0
                    pc = self.simple(pc, 8 if aux == 2 else 7)
                    action = 7 if aux == 2 else 6
                elif decision == "pause":
                    paused = 1
                elif decision == "reopen":
                    paused = 0
                elif decision == "revoke":
                    pc, revoked = self.simple(pc, 11), 1

            request = prior + (state.pc, GROUPS.index(decision), who, arg, aux)
            ledger = (owner, paused, revoked, head, cursor, held, spent, status, progress)
            return State(ledger, pc, q, drained, offer, pending), request, ledger + (action,)
        return State(prior, pc, q, drained, offer, pending), (), ()

    def play(self, state, events):
        for event in events.split():
            insist(event in EVENTS, "event")
            step = self.transition(state, event)
            insist(step is not None, f"disabled event {event}")
            state, request, wanted = step
            insist(not request or self.host_step(request) == wanted, f"host result for {event}")
            state.invariant()
        return state
