#!/bin/sh
# Keep relative input paths in the caller's directory. Resolve the paired
# workers from the tool directory, even after moving the whole installation.
set -eu
lib=$(CDPATH='' cd -P "$(dirname "$0")/../lib" && pwd)
case ${0##*/} in
    apace-author)
        export APACE_AUTHOR_BUILD="$lib/apps/author/.build"
        exec "$lib/apps/author/apace-author" "$@" ;;
    apace-process) exec "$lib/process/apace-process" "$@" ;;
    apace-apx) exec "$lib/apx/apace-apx" "$@" ;;
    *) echo 'Run the commands in the bin directory created by apps/build.sh.' >&2; exit 2 ;;
esac
