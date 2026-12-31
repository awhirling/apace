batch=1
# Commands that need full call groups still take the ordinary path below.
# The worker and renderer see the same order within a chunk. Publish the
# new selection only after checking every reply, otherwise run individually.
prepare() (
    CDPATH='' cd "$work" || exit 2
    : > chunks
    : > ready
    set -- base.canon
    if [ "$both" = 1 ]; then set -- "$@" draft.canon; fi
    awk -v both="$both" -v keywords="$keywords" -f "$here/groups.awk" "$@" ordered > mixed || exit 2
    while read -r i n; do
        ./scalar < "request.$i" > answers || exit 1
        [ "$(wc -c < answers)" -eq "$((n * 452))" ] || exit 1
        od -An -v -tu4 answers > words || exit 1
        awk -v json="$json" -v base="$base" -v draft="$draft" -v checker="$checker" \
            -v keys="keys.$i" -v annotate=1 -f "$here/report.awk" words >> ready || exit 1
    done < chunks
    mv mixed ordered
)
prepare || : > "$work/ready"

# Both batch commands select known IDs. Index each immutable program once.
index_groups() (
    mkdir "$work/$1.parts"
    CDPATH='' cd "$work/$1.parts"
    awk -v batch=1 -f "$here/dependencies.awk" -f "$here/closure.awk" ../ordered "../$1.canon"
)
index_groups base
if [ "$both" = 1 ]; then index_groups draft; fi

print_detail() {
    while IFS= read -r line; do printf '  %s\n' "$line"; done < "$work/detail"
}

# A helper can fail before comparison. Keep its result with the owning
# function and keep checking the rest, including unrelated changed roots.
check_one() {
    if [ "$4" = ready ]; then
        # Read one complete result from the chunk stream. Every human
        # report ends with a blank line and JSON occupies exactly one line.
        {
            IFS= read -r seen
            test "$seen" = "$1"
            read -r verdict
            if [ "$json" = 1 ]; then
                IFS= read -r detail
                test -n "$detail"
            else
                while IFS= read -r line; do
                    [ -n "$line" ] || break
                    printf '%s\n' "$line"
                done > "$work/detail"
                test -s "$work/detail"
            fi
        } <&3
    elif [ "$4" = compare ]; then
        set +e
        (set -e; compare_function "$1") > "$work/one"
        rc=$?
        set -e
        {
            read -r verdict
            if [ "$json" = 1 ]; then
                # Each machine result is exactly one line after the verdict.
                IFS= read -r detail
                test -n "$detail"
                if IFS= read -r trailing; then echo 'Extra scalar result.' >&2; exit 2; fi
            else
                cat > "$work/detail"
                test -s "$work/detail"
            fi
        } < "$work/one"
        case $rc:$verdict in
            0:established|1:unknown|1:refuted) ;;
            *) echo 'Incomplete scalar check.' >&2; exit 2 ;;
        esac
    else
        verdict=unknown
        if [ "$json" = 1 ]; then
            detail=$(printf '{"status":"unknown","reason":"%s"}' "$4")
        else
            case $4 in
                new_definition) echo 'New definition.' ;;
                removed_definition) echo 'Removed definition.' ;;
                definition_kind) echo 'Definition kind changed.' ;;
                record) echo 'Record comparison is unsupported.' ;;
                export) echo 'Export changed.' ;;
                *) exit 2 ;;
            esac > "$work/detail"
        fi
    fi
    if [ "$json" = 1 ]; then
        printf '%s{"target":"%s","label":"%s","role":"%s","result":%s}' "$comma" "$1" "$2" "$3" "$detail"
        comma=,
    elif [ "$both" = 0 ]; then
        printf '%s  %s  %s\n' "$2" "$verdict" "$1"
        if [ "$verdict" != established ]; then print_detail; fi
    else
        printf '\n%s  %s  %s  %s\n' "$2" "$3" "$verdict" "$1"
        print_detail
    fi
}
comma=
established=0
refuted=0
unknown=0
excluded=0
while read -r id name role action; do
    if [ "$action" = excluded ]; then excluded=$((excluded + 1)); continue; fi
    check_one "$id" "$name" "$role" "$action"
    case $verdict in
        established) established=$((established + 1)) ;;
        refuted) refuted=$((refuted + 1)) ;;
        unknown) unknown=$((unknown + 1)) ;;
        *) exit 2 ;;
    esac
done < "$work/ordered" 3< "$work/ready" > "$work/rows"
if [ "$json" = 1 ]; then
    if [ "$both" = 1 ]; then
        printf '{"version":1,"base":"%s","draft":"%s","checker":"%s",' "$base" "$draft" "$checker"
    else
        printf '{"version":1,"base":"%s","checker":"%s","excluded":%d,' "$base" "$checker" "$excluded"
    fi
    printf '"established":%d,"refuted":%d,"unknown":%d,"definitions":[' "$established" "$refuted" "$unknown"
    cat "$work/rows"
    printf ']}\n'
elif [ "$both" = 0 ]; then
    printf '%s established, %s refuted, %s unknown, %s non-scalar\n' "$established" "$refuted" "$unknown" "$excluded"
    cat "$work/rows"
elif [ -s "$work/rows" ]; then
    printf '%s established, %s refuted, %s unknown\n' "$established" "$refuted" "$unknown"
    cat "$work/rows"
else
    echo 'No definition changes. No comparisons needed.'
fi
if [ "$both" = 0 ] && [ "$established" = 0 ]; then exit 1; fi
test "$refuted" = 0 && test "$unknown" = 0
