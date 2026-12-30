# A helper can fail before comparison. Keep its result with the owning
# function and keep checking the rest, including unrelated changed roots.
check_one() {
    if [ "$4" = compare ]; then
        set +e
        (set -e; annotate=1; compare_function "$1") > "$work/one"
        rc=$?
        set -e
        read -r verdict < "$work/one"
        case $rc:$verdict in
            0:established|1:unknown|1:refuted) ;;
            *) echo 'Incomplete scalar check.' >&2; exit 2 ;;
        esac
        sed '1d' "$work/one" > "$work/detail"
        test -s "$work/detail"
    else
        verdict=unknown
        if [ "$json" = 1 ]; then
            printf '{"status":"unknown","reason":"%s"}\n' "$4" > "$work/detail"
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
        printf '%s{"target":"%s","label":"%s","role":"%s","result":' "$comma" "$1" "$2" "$3"
        tr -d '\n' < "$work/detail"
        printf '}'
        comma=,
    elif [ "$both" = 0 ]; then
        printf '%s  %s  %s\n' "$2" "$verdict" "$1"
        if [ "$verdict" != established ]; then sed 's/^/  /' "$work/detail"; fi
    else
        printf '\n%s  %s  %s  %s\n' "$2" "$3" "$verdict" "$1"
        sed 's/^/  /' "$work/detail"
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
    esac
done < "$work/ordered" > "$work/rows"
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
