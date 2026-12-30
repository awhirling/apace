#!/bin/sh
# First Apple silicon build, using a local Linux amd64 image for the seed.
set -eu
umask 077
export LC_ALL=C
unset CDPATH
if [ "$#" != 1 ] || [ -z "$1" ] || [ "${1#-}" != "$1" ]; then
    echo "Usage: $0 LOCAL_LINUX_IMAGE" >&2
    exit 2
fi
if [ "$(uname -s)-$(uname -m)" != Darwin-arm64 ]; then
    echo 'Run this first build on Apple silicon.' >&2
    exit 1
fi
image=$1
command -v docker >/dev/null || { echo 'Docker is required for this build route.' >&2; exit 1; }
TMPDIR=${TMPDIR:-/tmp}
case $TMPDIR in /*) ;; *) TMPDIR=$PWD/$TMPDIR ;; esac
export TMPDIR
cd "$(dirname "$0")/../.."
work=$(mktemp -d "$TMPDIR/apace-first.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Transfer only the inputs used by the seed, compiler B and cross build.
# Keep the checkout, git metadata and locally built tools off the mounts.
mkdir "$work/input" "$work/output"
awk '{ print $2 }' bootstrap/seed/0/sha256sums compiler/sha256sums \
    compiler/macos/sha256sums > "$work/files"
printf '%s\n' compiler/build.sh compiler/sha256sums compiler/macos/build.sh \
    compiler/macos/sha256sums apps/inspect/inspect.apace >> "$work/files"
while IFS= read -r path; do
    case /$path/ in */../*|*//*)
        echo "Invalid input path in build manifest." >&2
        exit 1 ;;
    esac
    mkdir -p "$work/input/${path%/*}"
    cp "$path" "$work/input/$path"
done < "$work/files"

docker run --rm --pull=never --platform linux/amd64 --network none \
    --read-only --tmpfs /tmp:exec,nosuid,size=512m \
    -v "$work/input:/src:ro" -v "$work/output:/result" -w /src \
    --entrypoint /bin/sh "$image" -ec '
        export TMPDIR=/tmp
        linux=$(compiler/build.sh)
        cross=$(compiler/macos/build.sh cross "$linux/compiler/b2")
        cp "$cross/mac.apace" "$cross/mac0.o" "$cross/"*.cross.o /result/
    ' >&2

# The native build checks the source, the compiler object and all fixtures.
native=$(compiler/macos/build.sh bootstrap "$work/output")
compiler/macos/tests/run.sh "$native/mac2" >&2
printf '%s\n' "$native"
