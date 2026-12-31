#!/bin/sh
# Preflight the resolved write grants before publishing a pure B task.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
both=0
json=0
preserve=1
. "$here/engine.sh"
. "$here/product.sh"
check_program "$1" base
awk -f "$here/signatures.awk" "$work/base.canon" > "$work/methods"
# The native author resolves grants to stable IDs. Several disjoint grants
# can refer to the same function. Only semantic writes need a proof.
awk '
    NR == FNR { method[$1] = ($4 == "compare" ? "scalar" : "structured"); next }
    {
        for (i=1; i<=NF; i++) if ($i == "(write") {
            id = $(i+1)
            if (!(id in method)) exit 1
            if (!(id in selected)) order[++n] = id
            if (!selected[id]) selected[id] = "label"
            if ($(i+2) != "label)") selected[id] = method[id]
        }
    }
    END {
        if (!n) exit 1
        for (i=1; i<=n; i++) print order[i], selected[order[i]]
    }
' "$work/methods" "$2" > "$work/grants"
while read -r id method; do
    case $method in
        label) echo "$id  Label only. No contract check required." ;;
        scalar) echo "$id  Scalar baseline."; (compare_function "$id") ;;
        structured) echo "$id  Structured baseline."; (product "$id") ;;
    esac
done < "$work/grants"
