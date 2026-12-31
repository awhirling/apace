"""Independent concrete callback and handover checks on both pinned programs."""

from adapter_model import implementation, lanes
from fixtures import require

QUEUE = "@9eb25f149e912865f11bd4d2933160a4"
MESSAGE = tuple(b"ok=12\n")


class Controller:
    def __init__(self, adapter):
        self.adapter = adapter
        self.phase = 0

    def step(self, cmd, *action):
        result = implementation(self.adapter, self.phase, cmd)
        require(result is not None and result[1] == (*action, *lanes()),
                f"Unexpected response to phase {self.phase}, command {cmd}: {result}")
        self.phase = result[0]

    def simple(self, event, action):
        self.step((event,) + (0,) * 12, action, 0, 0)

    def callback(self, held, data, outcome):
        size = len(data)
        self.step((3, 0, 1, 1, 0, 1, size, *lanes()), 0, 0, 0)  # stale
        self.step((3, 0, 1, 1, 1, 1, size, *lanes()), 2, 0, size)
        self.step((4, held, 0, 0, 0, 0, size, *lanes(data)), *outcome)
        self.step((3, 0, 1, 1, 1, 1, size, *lanes()), 0, 0, 0)  # duplicate


def sweep(adapter):
    controller = Controller(adapter)
    good = bad = 0
    for held in range(1, 7):
        for tag in range(256):
            for count in (None, *range(8), 0xffffffff):
                data = (tag,) if count is None else (tag, *count.to_bytes(4, "little"))
                outcome = (4, 0, 0)
                if count is None and tag in (1, 2):
                    outcome = (3, tag + 1, 0)
                if tag == 0 and count is not None and 1 <= count <= held:
                    outcome = (3, 1, count)
                controller.phase = 2
                controller.callback(held, data, outcome)
                if controller.phase == 11:
                    bad += 1
                else:
                    good += 1
    require((good, bad) == (33, 15327), "Unexpected callback totals")


def handover(adapter, queue):
    controller = Controller(adapter)
    state = (0,) * 7
    cursor = spent = hold = 0
    pending = ()
    drained = []

    def provider(*cmd):
        nonlocal state
        result = queue.run(QUEUE, (*state, *cmd))
        require(result is not None and result[0] == 0 and result[2] >= 7,
                f"Unexpected provider response to {cmd}: {result}")
        _, output, used = result
        state = output[:7]
        answer = output[7:used]
        if cmd == (68,):
            drained.extend(answer)
        return answer

    def submit(suffix):
        nonlocal hold, pending
        cmd = (0, cursor, 0, 0, 0, 0, 0, *MESSAGE)
        result = implementation(adapter, controller.phase, cmd)
        require(result == (1, (1, 0, 6 - cursor, *lanes(suffix))), "Incorrect offer")
        controller.phase, action = result
        hold = action[2]
        pending = provider(87, *action[3:3 + hold])

    def settle(progress):
        nonlocal hold, spent
        outcome = (3, 1, progress) if progress else (3, 2, 0)
        controller.callback(hold, pending, outcome)
        spent += progress
        hold = 0
        if not progress:
            provider(65)

    def finish():
        nonlocal cursor
        controller.simple(6, 5)
        controller.simple(6, 0)
        controller.simple(7, 0)
        cursor = spent

    submit(MESSAGE)
    controller.simple(2, 0)
    controller.simple(10, 0)
    controller.simple(9, 0)
    require((controller.phase, hold, spent) == (2, 6, 0), "Lost delayed offer")
    settle(3)
    require((spent, cursor) == (3, 0), "Incorrect charge before commit")
    finish()
    submit(b"12\n")
    provider(68)  # Drain after blocking but before arming.
    settle(0)
    require(state == (1, 2, 0, 3, 111, 107, 61), "Missing readiness latch")
    controller.simple(6, 0)  # No reentry during submit.
    controller.simple(2, 0)
    finish()
    controller.simple(9, 7)
    controller.step((5, 0, 1, 0, 1, 0, 0, *lanes()), 0, 0, 0)
    require(controller.phase == 9, "Lost parked phase after transfer")
    controller.step((5, 0, 1, 1, 1, 0, 0, *lanes()), 6, 0, 0)
    provider(78)
    submit(b"12\n")
    settle(1)
    controller.simple(2, 0)
    finish()
    for _ in range(3):
        provider(68)
    submit(b"2\n")
    settle(2)
    controller.simple(2, 0)
    finish()
    provider(68)
    provider(68)
    require(tuple(drained) == MESSAGE and (spent, hold, controller.phase) == (6, 0, 0),
            "Incorrect stream after handover")
