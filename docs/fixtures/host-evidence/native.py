"""Generate native requests and independently predict each draft's results."""

from collections import Counter

from host_model import insist, origins


DIFFERENCES = {"base": 0, "charge": 560, "early": 41, "repeat": 48, "revoke": 20, "wake": 144}
TAGS = dict(zip(origins(0, 12), range(244, 256)))


def lane(values, width):
    return bytes(TAGS.get(x, x) for x in values).ljust(width, b"\0")


def predict(variant, frame, wanted):
    # Every call starts from the reference state, including after a bad answer.
    owner, paused, revoked, head, cursor, held, spent = frame[:7]
    phase, decision, who, arg, aux = frame[9:]
    action = wanted[-1]
    out = list(wanted)
    if variant == "charge" and decision == 1 and arg:
        out[6] = spent + held
    if (variant == "early" and decision == 5 and phase == 5 and owner == who == 1
            and paused and not revoked and arg):
        out[0], out[1], out[9] = 2, 0, 8
    if variant == "repeat" and action == 6 and not aux:
        out[3] = head
    if variant == "revoke" and action == 2 and revoked:
        out[5], out[7], out[9] = 6 - cursor, 0, 1
    if variant == "wake" and action == 9 and owner == 2:
        out[9] = 0
    return tuple(out)


def native(model, domain):
    frames = bytearray()
    expected = {variant: bytearray() for variant in DIFFERENCES}
    differences = Counter()
    insist(len(domain.answers) == 31904, "host count")
    for frame, wanted in domain.answers.items():
        insist(len(frame) == 14 and len(wanted) == 10, "host frame")
        frames.extend(b"\0\x0e" + bytes(frame))
        for variant, data in expected.items():
            out = predict(variant, frame, wanted)
            differences[variant] += out != wanted
            data.extend(b"\0\x0a" + lane(out, 12))
    insist(dict(differences) == DIFFERENCES, "native disagreements")

    # Sort the colon-terminated worker frame keys to keep replay order stable.
    for kind, worker, count in ((1, model.adapter, 136), (2, model.queue, 661)):
        insist(len(worker.calls) == count, "worker count")
        for frame in sorted(worker.calls, key=lambda f: " ".join(map(str, f)) + ":"):
            status, out, size = worker.calls[frame]
            insist(8 <= len(frame) <= 14 and status == 0 and 7 <= size <= 12, "worker frame")
            insist(len(out) >= size, "published worker bytes")
            frames.extend(bytes((kind, len(frame))) + lane(frame, 14))
            result = bytes((0, size)) + lane(out[:size], 12)
            for data in expected.values():
                data.extend(result)
    return bytes(frames), {variant: bytes(data) for variant, data in expected.items()}
