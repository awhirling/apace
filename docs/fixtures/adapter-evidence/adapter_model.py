"""Reference obligations for callback_write 0. Only the source sees a phase byte."""

from itertools import product

ENTRY = "@389a13d6d8d05b251d1a89fbf857c86e"
PHASES = (
    "open", "entering", "pending", "inline", "inline_wait", "recorded",
    "recorded_wait", "claimed", "claimed_wait", "parked", "failed", "isolated",
)
SIMPLE = {
    "deny": 1, "return": 2, "claim": 6, "commit": 7, "fail": 8,
    "move": 9, "timeout": 10, "revoke": 11,
}
RETURN = {"entering": "pending", "inline": "recorded", "inline_wait": "recorded_wait"}
CLAIM = {"recorded": "claimed", "recorded_wait": "claimed_wait"}
COMMIT = {"claimed": "open", "claimed_wait": "parked"}
WAKE = {"inline_wait": "inline", "recorded_wait": "recorded",
        "claimed_wait": "claimed", "parked": "open"}


def lanes(values=()):
    return tuple(values) + (0,) * (6 - len(values))


def step(phase, action=0, status=0, count=0, data=()):
    return phase, (action, status, count, *lanes(data))


def reference(phase, command):
    event, offset, channel, binding, ticket, released, size = command[:7]
    data = command[7:]
    matched = channel and binding and ticket
    if event == 0 and phase == "open":
        return step("entering", 1, 0, 6 - offset, data[offset:])
    if event == 1 and phase == "open":
        return step("inline", 3, 4)
    if event == 2:
        return step(RETURN.get(phase, phase))
    if event == 3 and matched and phase in ("entering", "pending"):
        if released and size in (1, 5):
            return step(phase, 2, 0, size)
        return step("isolated", 4)
    if event == 4:
        after = "inline" if phase == "entering" else "recorded"
        if size == 1 and data[0] == 1:
            return step(after + "_wait", 3, 2)
        if size == 1 and data[0] == 2:
            return step(after, 3, 3)
        if size == 5 and data[0] == 0 and data[2:5] == (0, 0, 0):
            count = data[1]
            if isinstance(count, int) and 1 <= count <= offset:
                return step(after, 3, 1, count)
        return step("isolated", 4)
    if event == 5 and matched and phase in WAKE:
        return step(WAKE[phase], 6)
    if event == 6 and phase in CLAIM:
        return step(CLAIM[phase], 5)
    if event == 7 and phase in COMMIT:
        return step(COMMIT[phase])
    if event == 8 and phase in COMMIT:
        return step("failed")
    if event == 9 and phase in ("open", "parked"):
        return step(phase, 7)
    return step(phase)


def implementation(program, code, command):
    result = program.run(ENTRY, (code, *command))
    if result is None:
        return None
    status, output, used = result
    if status != 0 or used != 10 or len(output) != 10:
        return None
    return output[0], output[1:]


def payload_classes():
    for tag in (0, 1, 2, "hi3"):
        yield (tag,)
    # Wrong tag, first nonzero high count byte, then all high bytes zero.
    yield ("hi1", "lo", "x", "y", "z")
    yield (0, "lo", "hi1", "y", "z")
    yield (0, "lo", 0, "hi1", "z")
    yield (0, "lo", 0, 0, "hi1")
    for count in (0, 1, 2, 3, 4, 5, 6, "hi7"):
        yield (0, count, 0, 0, 0)


def commands(phase):
    message = tuple(f"m{i}" for i in range(6))
    for cursor in range(6):
        yield (0, cursor, 0, 0, 0, 0, 0, *message)
    for event in SIMPLE.values():
        yield (event,) + (0,) * 12
    for bits in product(range(2), repeat=3):
        yield (5, 0, *bits, 0, 0, *lanes())
        for released, size in product(range(2), range(7)):
            yield (3, 0, *bits, released, size, *lanes())
    if phase in ("entering", "pending"):
        for held, data in product(range(1, 7), payload_classes()):
            yield (4, held, 0, 0, 0, 0, len(data), *lanes(data))
