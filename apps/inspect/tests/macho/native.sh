#!/bin/sh
# Compare the summary with Apple's object reader for locally built products.
set -eu
umask 077
export LC_ALL=C
if [ "$#" -lt 2 ] || [ ! -x "$1" ]; then
    echo "Usage: $0 INSPECTOR OBJECT_OR_EXECUTABLE ..." >&2
    exit 2
fi
inspector=$1
shift
work=$(mktemp -d "${TMPDIR:-/tmp}/inspect-darwin.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
for path do
    xcrun otool -l "$path" > "$work/load"
    awk '
        function decimal(hex,   i,n) {
            n = 0
            for (i=3; i<=length(hex); i++)
                n = n * 16 + index("0123456789abcdef", substr(tolower(hex),i,1)) - 1
            return n
        }
        $1 == "entryoff" { main = $2 }
        $1 == "sectname" { name = $2; active = 1 }
        active && $1 == "segname" { seg = $2 }
        active && $1 == "offset" { pos = $2 }
        active && $1 == "size" { bytes = decimal($2) }
        active && $1 == "nreloc" { count = $2 }
        active && $1 == "flags" {
            kind = decimal($2) % 256
            at = kind == 1 || kind == 12 || kind == 18 ? "zero-fill" : "file+" pos
            rows[++n] = sprintf("%s,%s   %s   %.0f byte%s   %s relocation%s", seg, name,
                at, bytes, (bytes == 1 ? "" : "s"), count, (count == 1 ? "" : "s"))
            active = 0
        }
        END {
            if (!n || active) exit 1
            print "Mach-O 64   arm64   " (main ? "executable   entry file+" main : "object")
            for (i=1; i<=n; i++) print rows[i]
        }
    ' "$work/load" > "$work/expected"
    "$inspector" < "$path" > "$work/actual"
    cmp "$work/expected" "$work/actual"
done
echo "Matched otool on $# Mach-O files."
