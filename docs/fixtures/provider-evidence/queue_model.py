"""Derive the queue_write 0 obligations independently of evidence and physical layout."""

from itertools import product
from typing import NamedTuple


KEYS = (
    "advance 1", "advance 2", "advance 3", "blocked", "closed", "drain byte",
    "drain empty", "close", "arm", "consume", "refuse", "framing",
)
WRITE, DRAIN, CLOSE, ARM, CONSUME = 87, 68, 67, 65, 78
REJECT = "reject"


def valid_control(head, size, closed, watch):
    return (head < 3 and size <= 3 and closed <= 1 and
            (watch <= 1 or watch == (3 if closed or size < 3 else 2)))


def fifo(frame):
    head, size = frame[:2]
    return tuple(frame[4 + (head + i) % 3] for i in range(size))


def observe(result):
    """Return the logical observation and the exact published prefix."""
    if result is None:
        return "unknown", ()
    status, output, count = result
    if status == 1 and count == 0:
        return REJECT, ()
    if status != 0 or len(output) != 12 or not isinstance(count, int) or not 7 <= count <= 12:
        return "invalid", ()
    prefix = output[:count]
    control = prefix[:4]
    if not all(isinstance(x, int) for x in control) or not valid_control(*control):
        return "invalid", prefix
    return (prefix[2], prefix[3], fifo(prefix), prefix[7:]), prefix


def reference(frame):
    """Choose a group and expected observation from a well-framed command."""
    _, size, closed, watch = frame[:4]
    cmd = frame[7]
    occupied, reply = fifo(frame), ()
    if cmd == WRITE and watch == 0:
        if closed:
            key, reply = "closed", (2,)
        elif size == 3:
            key, watch, reply = "blocked", 1, (1,)
        else:
            count = min(len(frame) - 8, 3 - size)
            key = f"advance {count}"
            occupied += frame[8:8 + count]
            reply = (0, count, 0, 0, 0)
    elif cmd == DRAIN:
        key = "drain byte" if size else "drain empty"
        if size:
            reply, occupied = occupied[:1], occupied[1:]
            if watch == 2:
                watch = 3
    elif cmd == CLOSE:
        key, closed = "close", 1
        if watch == 2:
            watch = 3
    elif cmd == ARM and watch == 1:
        key, watch = "arm", 3 if closed or size < 3 else 2
    elif cmd == CONSUME and watch == 3:
        key, watch = "consume", 0
    else:
        return "refuse", REJECT
    return key, (closed, watch, occupied, reply)


def rows():
    """Short frames, invalid control intervals and all valid states and commands."""
    for length in range(8):
        yield tuple(f"free{i}" for i in range(length)), "framing", REJECT
    limits = (3, 4, 2, 4)
    for fields in product(*(range(limit + 1) for limit in limits)):
        control = tuple(f"hi{n}" if n == limit else n for n, limit in zip(fields, limits))
        state = control + ("x", "y", "z")
        valid = valid_control(*fields)
        if valid:
            for op in (DRAIN, CLOSE, ARM, CONSUME):
                frame = state + (op,)
                yield frame, *reference(frame)
        yield state + ("other" if valid else "opcode",), "framing", REJECT
        for length in range(1, 7):
            payload = tuple(f"b{i}" for i in range(length))
            if valid:
                frame = state + (WRITE,) + payload
                yield frame, *reference(frame)
            yield state + ("nonwrite" if valid else "opcode",) + payload, "framing", REJECT


class Origins(NamedTuple):
    base: str
    positions: tuple
    update: str
    terms: tuple

    def predict(self, frame):
        if len(frame) < 8 or not all(isinstance(x, int) for x in frame[:4]):
            return None
        prior = fifo(frame)
        if not prior and (self.base == "tail" or "first" in self.terms):
            return None
        if any(8 + i >= len(frame) for i in self.positions):
            return None
        occupied = prior[1:] if self.base == "tail" else prior
        occupied += tuple(frame[8 + i] for i in self.positions)
        watch = frame[3]
        if self.update == "due":
            watch = 1
        elif self.update == "clear":
            watch = 0
        elif self.update == "notify" and watch == 2:
            watch = 3
        elif self.update == "check":
            watch = 3 if frame[2] or frame[1] < 3 else 2
        reply = tuple(prior[0] if term == "first" else term for term in self.terms)
        closed = 1 if frame[7] == CLOSE else frame[2]
        return closed, watch, occupied, reply


class Trace(NamedTuple):
    events: tuple
    answer: tuple

    def refutes(self, group, run):
        # Replay every prefix. The evidence cannot set the private state.
        state = (0,) * 7
        for step, event in enumerate(self.events, 1):
            frame = state + event
            key, expected = reference(frame)
            if expected == REJECT:
                return False
            actual, prefix = observe(run(frame))
            if step == len(self.events):
                return group == key and prefix == self.answer and actual != expected
            if key == "closed" or actual != expected:
                return False
            state = prefix[:7]
        return False
