#!/bin/sh
# Print a complete program with one helper and N-1 direct callers.
set -eu
export LC_ALL=C
cd "$(dirname "$0")/../../.."
usage() {
    echo "Usage: $0 COUNT [mask|equivalent|fault]" >&2
    exit 2
}
case ${1-} in ''|0*|*[!0-9]*|?????*) usage ;; esac
[ "$#" -le 2 ] && [ "$1" -ge 2 ] && [ "$1" -le 1022 ] || usage
case ${2-mask} in
    mask) body='(band n 31)' ;;
    equivalent) body='(band 31 n)' ;;
    fault) body='(add n 1)' ;;
    *) usage ;;
esac
cat docs/fixtures/reverse.apace
awk -v n="$1" -v body="$body" 'BEGIN {
    for (i = n; i >= 1; i--) {
        printf "(fn @%032x (label id%d) (export) ", i, i
        printf "(contract (in (n u8)) (out u8) (require true) (ensure true)) (body "
        if (i == 1) printf "%s", body
        else printf "(use f @%032x) (call f n)", 1
        print "))"
    }
}'
