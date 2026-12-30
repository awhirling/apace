#!/bin/sh
# Keep one checked head and its native graph index for this session.
set -eu
umask 077
export LC_ALL=C
bin=${1:?supply the directory containing check}
shift
show_graph=no
if [ "${1:-}" = --graph ]; then
    show_graph=yes
    shift
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-session.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cp "$bin/check" "$work/check"
head_bytes=
head_id=0
request=0

unexpected() {
    echo "Unexpected checker response for request $request." >&2
    exit 1
}

save_index() {
    # The first line is the decision. Only a successful native decision
    # carries a fixed-size index. Keep binary data out of shell variables.
    tail -n +2 "$work/output" > "$work/index"
    index_sum=$(cksum < "$work/index")
    case "$index_sum" in *' 14336') ;; *) unexpected ;; esac
}

check_index() {
    if [ -f "$work/index" ] && [ "$(cksum < "$work/index")" = "$index_sum" ]; then
        return
    fi
    # Recover only from the private frozen head, never from the original path.
    printf 'request=%s head=%s index=rebuild\n' "$request" "$head_id" >&2
    printf '\000\000%s' "$head_bytes" > "$work/input"
    "$work/check" < "$work/input" > "$work/output"
    IFS= read -r rebuilt < "$work/output" || unexpected
    [ "$rebuilt" = "$head_decision" ] || unexpected
    save_index
}

describe_graph() {
    # The checker supplies all edges and reuse decisions. Translate dense
    # slots back to the IDs in this snapshot for display.
    od -An -v -tu1 -j2048 -N2048 "$work/index" > "$work/rows"
    awk -v request="$request" '
        function value(slot, col, bytes,    v, j) {
            v = 0
            for (j = bytes-1; j >= 0; j--) v = v*256 + b[64*slot+col+j]
            return v
        }
        function members(bits,    list, j) {
            for (j=1; j<=n; j++) if (int(bits / (2^j)) % 2)
                list = list (list ? "," : "") id[j]
            return list ? list : "-"
        }
        { for (k=1; k<=NF; k++) b[pos++] = $k }
        END {
            n = b[0]
            if (pos != 2048 || n < 1 || n > 31) exit 1
            for (i=1; i<=n; i++) {
                id[i] = "@"
                for (j=8; j<40; j++) id[i] = id[i] sprintf("%c", b[64*i+j])
            }
            split("none contract body both", parts)
            split("reuse check-new check-contract check-body derive-from-contract check-helper-dependency", action)
            split("reuse reuse-helper-contract check-body check-helper-dependency compare-contract compare-answers", pub)
            for (i=1; i<=n; i++) {
                code = b[64*i+53]
                check = i == b[1] ? pub[code+1] : action[code]
                printf "graph request=%d id=%s at=%d contract=%d body=%d binds=%s callers=%s reused=%s check=%s admitted=%d\n",
                    request, id[i], value(i,40,2), value(i,42,2), value(i,44,2),
                    members(value(i,46,4)), members(value(i,0,4)),
                    parts[1+b[64*i+52]], check, value(i,4,4)
            }
        }
    ' "$work/rows" >&2
}

consider() {
    request=$((request + 1))
    # Read at most one byte beyond the source limit, even on a cold start.
    head -c 32767 < "$1" > "$work/edit"
    if [ "$head_id" -gt 0 ]; then
        check_index
    elif [ "$(wc -c < "$work/edit")" -gt 32766 ]; then
        printf 'request=%s head=0 input=too-large\n' "$request" >&2
        echo 'unknown input_limit 32766'
        return
    fi
    {
        printf '\000%s\000' "$head_bytes"
        if [ "$head_id" -gt 0 ]; then
            cat "$work/index" "$work/edit"
        else
            cat "$work/edit"
        fi
    } > "$work/input"
    "$work/check" < "$work/input" > "$work/output" || {
        code=$?
        if [ "$code" = 64 ]; then
            printf 'request=%s head=%s input=too-large\n' "$request" "$head_id" >&2
            echo 'unknown input_limit 32766'
            return
        fi
        exit "$code"
    }
    IFS= read -r reply < "$work/output" || unexpected

    # A conditional result always refers to the exact head in this request.
    # Never accept one to initialize the session or honor a client verdict.
    if [ "$head_id" -eq 0 ]; then trace=cold; else trace=validation; fi
    case "$reply" in
        'if '*)
            [ "$head_id" -gt 0 ] || unexpected
            read -r _ p h reply <<EOF
$reply
EOF
            case "$p" in
                0) public=reuse ;;
                1) public=reuse-helper-contract ;;
                2) public=check-body ;;
                3) public=check-helper-dependency ;;
                4) public=compare-contract ;;
                5) public=compare-answers ;;
                6) public=check-failed-helper ;;
                *) unexpected ;;
            esac
            case "$h" in
                0) helper=absent ;;
                1) helper=reuse ;;
                2) helper=check-new ;;
                3) helper=check-contract ;;
                4) helper=check-body ;;
                5) helper=derive-from-contract ;;
                6) helper=check-helper-dependency ;;
                7) helper=multiple ;;
                *) unexpected ;;
            esac
            trace="public=$public helper=$helper"
            case "$reply" in
                'established exact '*) [ "$p" != 6 ] || unexpected ;;
                'refuted '*|'unknown '*) ;;
                *) unexpected ;;
            esac ;;
        'established '*)
            [ "$head_id" -eq 0 ] || unexpected
            ;;
        'invalid '*|'unknown '*|'refuted '*) ;;
        *) unexpected ;;
    esac
    printf 'request=%s head=%s %s\n' "$request" "$head_id" "$trace" >&2
    case "$reply" in
        'established '*)
            counts=${reply#established }
            head_decision="established ${counts#exact }"
            read -r _ new_public new_helper <<EOF
$head_decision
EOF
            [ "$new_public" -gt 0 ] && [ "$new_helper" -ge 0 ] || unexpected
            save_index
            # Only validated ASCII source can enter the shell. The sentinel
            # preserves every trailing newline, including an empty last line.
            head_bytes=$(cat "$work/edit" && printf .)
            head_bytes=${head_bytes%.}
            head_id=$request ;;
    esac
    if [ "$show_graph" = yes ] && [ "$head_id" = "$request" ]; then describe_graph; fi
    printf '%s\n' "$reply"
}

if [ "$#" -gt 0 ]; then
    for file do consider "$file"; done
else
    while IFS= read -r file || [ -n "$file" ]; do consider "$file"; done
fi
