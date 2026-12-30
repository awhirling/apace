#!/bin/sh
# Reuse the running-host fixture for each side of a simulated restart.
set -eu
umask 077
export LC_ALL=C
work=$(mktemp -d "${TMPDIR:-/tmp}/writer-recovery.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

program() {
    apps/author/apace-author canon "docs/fixtures/$1.apace" > "$work/$2"
    test "$(openssl dgst -sha256 -r "$work/$2" | awk '{print $1}')" = "$3"
    apps/author/apace-author check "$work/$2" >/dev/null
}
program host-evidence/host host ec2d2cb969c9187fd6ced1a9565734adc6dacc63fbafcd6600f76c6e4bc0c7e9
program adapter-evidence/adapter adapter fefd470370af764a7d9389c55159c7ebf94812f82a87f94e4878c700786dd24f
program provider/queue queue f290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7
awk -v host=@7993dabc878d862ac6173ead173879ca -v adapter=@389a13d6d8d05b251d1a89fbf857c86e \
    -v queue=@9eb25f149e912865f11bd4d2933160a4 \
    -f docs/fixtures/provider-evidence/source.awk -f docs/fixtures/adapter-evidence/model.awk \
    -f docs/fixtures/host-evidence/model.awk -f docs/fixtures/recovery/restart.awk \
    "$work/host" "$work/adapter" "$work/queue"
