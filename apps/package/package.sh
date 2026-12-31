#!/bin/sh
# Assemble a closed workspace offline. Only explicit directories and
# bundled source packages are inputs. Never run project code or hooks.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
a=$here/../author/apace-author
die() { echo "$*" >&2; exit 1; }
lock=0
if [ "${1:-}" = --lock ]; then lock=1; shift; fi
[ "$#" -gt 0 ] || die 'Usage: apace-author package [--lock] ROOT [DEPENDENCY ...]'
tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-package.XXXXXXXX")
tmp=$(CDPATH='' cd "$tmp" && pwd)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
copy() {
    [ -f "$1" ] && [ ! -L "$1" ] || die "Expected a regular file at $1"
    cat < "$1" > "$tmp/$2"
}
i=0
for dir do
    case $dir in
        +std_bounds|+std_binary|+std_sequence) dir="$here/../../stdlib/${dir#+}" ;;
    esac
    i=$((i+1))
    copy "$dir/apace.pkg" "m.$i"
    if [ "$i" = 1 ]; then
        if [ "$lock" = 0 ]; then copy "$dir/apace.lock" expected; fi
    else
        copy "$dir/apace.version" "v.$i"
    fi
    j=0
    for file in "$dir"/*.apace; do
        j=$((j+1))
        copy "$file" "s.$i.$j"
    done
done
cd "$tmp"
: > instances
: > ids
set -- m.* s.*
if [ "$i" -gt 1 ]; then set -- "$@" v.*; fi
# Reject NULs and other non-source bytes even on hosts whose awk stops at NUL.
: > invalid
for f do tr -d 'a-z0-9_@() \t\r\n' < "$f" >> invalid; done
[ ! -s invalid ] || die 'Package sources must use unquoted Apace forms.'
awk -v packages="$i" -f "$here/../author/forms.awk" -f "$here/package.awk" "$@" > template
digest() {
    if command -v sha256sum >/dev/null; then sum=$(sha256sum)
    else sum=$(shasum -a 256); fi
    echo "${sum%% *}"
}
# Order pins by package ID. Source file order and names are immaterial.
{
    cat direct
    while read -r id slot; do
        hash=$(digest < "object.$slot")
        printf ' (%s (%s) h%s)' "$id" "$(cat "version.$slot")" "$hash"
    done < pins
    printf '))\n'
} > selected
if [ "$lock" = 0 ] && ! cmp -s expected selected; then
    die 'The supplied dependencies differ from apace.lock. Review the output of package --lock.'
fi
# Use one stable derived ID per ordered type application, independent of
# the workspace, definition label, body and other specializations.
: > names
while read -r key; do
    hash=$(printf '%s\n' "$key" | digest)
    printf '%s @%.32s\n' "$key" "$hash" >> names
done < instances
awk '
    FILENAME=="ids" { taken[$1]=1; next }
    FILENAME=="names" {
        if (taken[$2]++) { print "Duplicate specialization ID." > "/dev/stderr"; exit 1 }
        name[$1]=$2
        next
    }
    {
        while (match($0, /@[0-9a-f]+_u(8|32)(_u(8|32))?/)) {
            key=substr($0,RSTART,RLENGTH)
            if (!(key in name)) exit 1
            $0=substr($0,1,RSTART-1) name[key] substr($0,RSTART+RLENGTH)
        }
        print
    }
' ids names template > draft
"$a" canon draft > program
"$a" check program > /dev/null
if [ "$lock" = 1 ]; then cat selected; else cat program; fi
