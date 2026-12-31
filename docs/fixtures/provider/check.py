#!/usr/bin/env python3
"""Compare the two local Apace models with a flat stream in dequeue order."""

from itertools import product
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from fixtures import ROOT, author, build, digest, require

QUEUE = "hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7"


def cases():
    # Distinct markers for the three stored bytes and six input positions.
    cells = bytes.fromhex("a1b2c3")
    data = bytes.fromhex("00ff01800a55")
    for head, size, closed, watch in product(range(3), range(4), range(2), range(4)):
        ready = closed or size < 3
        if (watch == 2 and ready) or (watch == 3 and not ready):
            continue

        def state(h=head, n=size, c=closed, w=watch, contents=cells):
            return bytes((h, n, c, w)) + contents

        q = state()
        order = cells[head:] + cells[:head]
        for length in range(1, 7):
            if watch:
                answer = None
            elif closed:
                answer = q + b"\x02"
            elif size == 3:
                answer = state(w=1) + b"\x01"
            else:
                count = min(length, 3 - size)
                flat = order[:size] + data[:count] + order[size + count:]
                ring = flat[-head:] + flat[:-head]
                answer = state(n=size + count, contents=ring) + bytes((0, count, 0, 0, 0))
            yield q + b"W" + data[:length], answer

        wake = 3 if watch == 2 else watch
        yield q + b"D", state((head + 1) % 3, size - 1, w=wake) + order[:1] if size else q
        yield q + b"C", state(c=1, w=wake)
        yield q + b"A", state(w=3 if ready else 2) if watch == 1 else None
        yield q + b"N", state(w=0) if watch == 3 else None


def exchange(queue, frame):
    result = subprocess.run([queue], input=frame, stdout=subprocess.PIPE)
    if result.returncode == 1 and not result.stdout:
        return None
    result.check_returncode()
    return result.stdout


def transitions(queue):
    total = successes = 0
    for frame, expected in cases():
        actual = exchange(queue, frame)
        require(actual == expected, f"{frame.hex()} expected {expected!r}, got {actual!r}")
        total += 1
        successes += actual is not None
    require((total, successes) == (720, 333), "Incomplete queue state coverage")

    # Bad head, occupancy, closure, watch, inconsistent watches and bad framing.
    for frame in (
        "0300000000000044", "0004000000000044", "0000020000000044",
        "0000000400000044", "0000000200000044", "0003000300000044",
        "00000000000000", "0000000000000057", "000000000000004400", "000000000000003f",
    ):
        require(exchange(queue, bytes.fromhex(frame)) is None, f"Accepted {frame}")
    print("Queue passed 720 transition cases and 10 malformed inputs.")


class Trace:
    def __init__(self, queue, writer):
        self.queue = queue
        self.writer = writer
        self.q = bytes(7)
        self.events = b""
        self.drained = b""
        self.host(b"")

    def host(self, events):
        # Replay the host. It sees the answer, never the ring.
        self.events += events
        result = subprocess.check_output([self.writer], input=self.events)
        self.view, self.confirmed = result[:6], result[6:]

    def step(self, command):
        response = exchange(self.queue, self.q + command)
        require(response is not None and len(response) >= 7, f"Rejected {command!r}")
        self.q = response[:7]
        return response[7:]

    def submit(self):
        self.host(b"S")
        require(self.view[1:4] in (b"-P0", b"-P1"), f"No submission in {self.view!r}")
        line = (b"ok=12\n", b"ok=13\n")[int(self.view[3:4])]
        return self.step(b"W" + line[-int(self.view[5:]):])

    def report(self, reply):
        if reply == b"\x01":
            self.host(b"B")
        elif reply == b"\x02":
            self.host(b"C")
        else:
            require(len(reply) == 5 and reply[0] == 0 and reply[2:] == bytes(3)
                    and 1 <= reply[1] <= 6, f"Bad reply {reply!r}")
            self.host(str(reply[1]).encode())

    @property
    def accepted(self):
        # Observe acceptance without consulting the reported count.
        head, size = self.q[:2]
        resident = (self.q[4:] * 2)[head:head + size]
        return self.drained + resident

    def run(self, events):
        for event in events.split():
            if event == b"W":
                self.report(self.submit())
            elif event == b"D":
                self.drained += self.step(event)
            elif event in (b"C", b"A"):
                self.step(event)
            elif event == b"N":
                self.step(event)
                self.host(event)
            elif event == b"K":
                self.host(event)
            elif event == b"PHgt":
                self.host(event)
                require(self.view == b"2-W030", "Handover while parked")
            else:
                raise ValueError(event)
            require(self.accepted == self.confirmed,
                    f"After {self.events!r} the queue accepted {self.accepted!r} "
                    f"and the host credited {self.confirmed!r}")


def traces(queue, writer):
    # Transfer while parked. Exercise drains on both sides of arming a watch.
    t = Trace(queue, writer)
    t.run(b"W K W A K PHgt D N W K W D D D A N K W K "
          b"W K W A K D D D N W K W A D D D N K W K D D")
    require(t.view == b"2-E200" and t.accepted == t.drained == b"ok=12\nok=13\n", "Transfer")

    # Close wakes a blocked writer. Earlier accepted bytes remain drainable.
    t = Trace(queue, writer)
    t.run(b"W K W A C N K W K D D D")
    require(t.view == b"1-F030" and t.drained == b"ok=", "Drain after close")
    t = Trace(queue, writer)
    t.run(b"W C K W K")
    require(t.view == b"1-F030" and t.accepted == b"ok=", "Retained bytes after close")

    # Delay the notification while the peer drains and the owner tries to leave.
    t = Trace(queue, writer)
    answer = t.submit()
    t.drained += t.step(b"D")
    t.host(b"?PH")
    require(t.drained == b"o" and t.accepted == b"ok=", "Partial drain")
    require(t.view == b"1PP006" and not t.confirmed, "Pending transfer")
    t.report(answer)
    require(t.view == b"1PA000" and t.accepted == t.confirmed, "Late answer")
    t.host(b"KH")
    require(t.view == b"2-R030", "Transfer after settlement")

    # Change a stored byte while preserving the entire successful notification.
    t = Trace(queue, writer)
    answer = t.submit()
    t.q = t.q[:-1] + b"!"
    t.report(answer)
    require(answer == bytes((0, 3, 0, 0, 0)) and t.view == b"1-A000", "False report")
    require(t.confirmed == b"ok=" and t.accepted == b"ok!", "Undetected byte change")
    print("The stream survived handover and closure. The byte check caught a false report.")


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        source = Path(directory) / "queue.apace"
        program = author("canon", ROOT / "provider/queue.apace")
        require(len(program) == 3064 and digest(program) == QUEUE, "Unexpected queue source")
        source.write_bytes(program)
        queue = build(source, directory)
        writer = build(ROOT / "host/writer.apace", directory)
        transitions(queue)
        traces(queue, writer)
