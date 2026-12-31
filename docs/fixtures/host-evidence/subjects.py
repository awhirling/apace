"""Select the three local programs independently of the submitted evidence."""

from fixtures import ROOT, author, pin
from host_model import Model

PROVIDER = "hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7"
QUEUE = "@9eb25f149e912865f11bd4d2933160a4"
CONTROLLER = "hfefd470370af764a7d9389c55159c7ebf94812f82a87f94e4878c700786dd24f"
ADAPTER = "@389a13d6d8d05b251d1a89fbf857c86e"
HOST = "@7993dabc878d862ac6173ead173879ca"
BASE = "hec2d2cb969c9187fd6ced1a9565734adc6dacc63fbafcd6600f76c6e4bc0c7e9"


def sources(work):
    for source, subject in (
        ("provider/queue.apace", PROVIDER),
        ("adapter-evidence/adapter.apace", CONTROLLER),
        ("host-evidence/host.apace", BASE),
    ):
        path = work / subject
        path.write_bytes(author("canon", ROOT / source))
        pin(path, subject)


def model(work, subject=BASE):
    return Model(work / subject, work / CONTROLLER, work / PROVIDER, HOST, ADAPTER, QUEUE)
