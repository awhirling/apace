batch=1
# A helper verdict is useful only on the exact side it was checked on.
# Finish each layer before starting the next. A failed helper supplies its
# evidence to every blocked caller. Oversized groups still run individually.
chunks() {
    while read -r i n; do
        ./scalar < "request.$i" > answers || return 1
        [ "$(wc -c < answers)" -eq "$((n * 452))" ] || return 1
        od -An -v -tu4 answers > words || return 1
        awk -v json="$json" -v base="$base" -v draft="$2" -v checker="$checker" \
            -v keys="keys.$i" -v proofs="$1" -v annotate=1 -f "$here/report.awk" words || return 1
    done < chunks
}
prepare() (
    CDPATH='' cd "$work" || exit 2
    : > blocked || exit 2
    : > states || exit 2
    : > plans || exit 2
    set -- base.canon
    if [ "$both" = 1 ]; then set -- "$@" draft.canon; fi
    for file do
        awk -v batch=1 -v plan="${file%.canon}" -f "$here/dependencies.awk" \
            -f "$here/closure.awk" ordered "$file" >> plans || exit 2
    done
    while :; do
        : > chunks || exit 2
        awk -v proofs=1 -v keywords="$keywords" -f "$here/groups.awk" states plans "$@" || exit 2
        [ -s chunks ] || break
        chunks 1 '' >> states || exit 1
    done
    awk -v both="$both" -v keywords="$keywords" -f "$here/groups.awk" states plans "$@" ordered > mixed || exit 2
    chunks 0 "$draft" > ready || exit 1
    awk -v blocked=1 -v json="$json" -v left_snapshot="$base" -v right_snapshot="$draft" \
        -v checker="$checker" -v annotate=1 -f "$here/report.awk" blocked > rejected || exit 1
    mv mixed ordered
)
# Both batch commands select known IDs. Index each immutable program once.
index_groups() (
    mkdir "$work/$1.parts"
    CDPATH='' cd "$work/$1.parts"
    awk -v batch=1 -v side="$1" -f "$here/dependencies.awk" -f "$here/closure.awk" ../ordered "../$1.canon"
)
: > "$work/ready"
: > "$work/rejected"
if [ -s "$work/ordered" ]; then
    prepare || {
        : > "$work/ready"
        : > "$work/rejected"
    }
    index_groups base
    if [ "$both" = 1 ]; then index_groups draft; fi
fi

# A new private function has no old answer to compare. Use the draft
# alone for the normal validity check, including its entire call closure.
check_extracted() (
    both=0
    base=$draft
    draft=
    work=$work/extracted
    mkdir -p "$work"
    if [ ! -f "$work/base.canon" ]; then
        ln -s ../draft.canon "$work/base.canon"
        ln -s ../draft.parts "$work/base.parts"
        ln -s ../scalar "$work/scalar"
    fi
    if [ "$2" = prove ]; then product "$1"; else compare_function "$1"; fi
)

print_detail() {
    while IFS= read -r line; do printf '  %s\n' "$line"; done < "$work/detail"
}

# Every text report ends with a blank line. JSON occupies exactly one line.
read_result() {
    IFS= read -r seen
    test "$seen" = "$1"
    read -r verdict guarantee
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
}
check_one() {
    guarantee=
    if [ "$4" = ready ]; then
        read_result "$1" <&3
    elif [ "$4" = blocked ]; then
        read_result "$1" <&4
        test "$verdict" = unknown
    elif [ "$4" = compare ] || [ "$4" = product ] || [ "$3" = extracted ]; then
        set +e
        (set -e
         case $4 in
             compare) compare_function "$1" ;;
             product) product "$1" ;;
             check|prove) check_extracted "$1" "$4" ;;
             *) exit 2 ;;
         esac) > "$work/one"
        rc=$?
        set -e
        {
            read -r verdict guarantee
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
        note=
        if [ "$verdict" = established ] && [ "$guarantee" = literal_true ]; then
            note='  No faults. Any result allowed.'
        fi
        printf '%s  %s  %s%s\n' "$2" "$verdict" "$1" "$note"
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
unrestricted=0
while read -r id name role action; do
    if [ "$action" = excluded ]; then excluded=$((excluded + 1)); continue; fi
    check_one "$id" "$name" "$role" "$action"
    case $verdict in
        established)
            established=$((established + 1))
            if [ "$guarantee" = literal_true ]; then unrestricted=$((unrestricted+1)); fi ;;
        refuted) refuted=$((refuted + 1)) ;;
        unknown) unknown=$((unknown + 1)) ;;
        *) exit 2 ;;
    esac
done < "$work/ordered" 3< "$work/ready" 4< "$work/rejected" > "$work/rows"
preserved=0
renamed=0
if [ -f "$work/dependents" ]; then
    # Do not infer anything until every changed definition has a verdict.
    verdict=unknown
    if [ "$refuted" = 0 ] && [ "$unknown" = 0 ]; then verdict=preserved; fi
    while read -r id name role action; do
        if [ "$verdict" = preserved ]; then preserved=$((preserved+1)); else unknown=$((unknown+1)); fi
        basis=calls
        if [ "$action" = label ]; then
            basis=label
            if [ "$verdict" = preserved ]; then renamed=$((renamed+1)); fi
        fi
        if [ "$json" = 1 ]; then
            printf '%s{"target":"%s","label":"%s","role":"%s","result":{"status":"%s","basis":"%s"}}' "$comma" "$id" "$name" "$role" "$verdict" "$basis"
            comma=,
        else
            printf '\n%s  %s  %s  %s\n' "$name" "$role" "$verdict" "$id"
        fi
    done < "$work/dependents" >> "$work/rows"
fi
if [ "$json" = 1 ]; then
    if [ "$both" = 1 ]; then
        printf '{"version":1,"base":"%s","draft":"%s","checker":"%s",' "$base" "$draft" "$checker"
    else
        printf '{"version":1,"base":"%s","checker":"%s","established_literal_true":%d,"excluded":%d,' "$base" "$checker" "$unrestricted" "$excluded"
    fi
    if [ -f "$work/dependents" ]; then printf '"preserved":%d,' "$preserved"; fi
    printf '"established":%d,"refuted":%d,"unknown":%d,"definitions":[' "$established" "$refuted" "$unknown"
    cat "$work/rows"
    printf ']}\n'
elif [ "$both" = 0 ]; then
    printf '%s established, %s refuted, %s unknown, %s non-scalar\n' "$established" "$refuted" "$unknown" "$excluded"
    if [ "$unrestricted" -gt 0 ]; then printf 'Established with (ensure true)  %s\n' "$unrestricted"; fi
    cat "$work/rows"
elif [ -s "$work/rows" ]; then
    callers=$((preserved-renamed))
    if [ "$renamed" = 1 ]; then printf '1 label-only edit, '
    elif [ "$renamed" -gt 1 ]; then printf '%d label-only edits, ' "$renamed"; fi
    if [ "$callers" = 1 ]; then printf '1 caller preserved, '
    elif [ "$callers" -gt 1 ]; then printf '%d callers preserved, ' "$callers"; fi
    printf '%s established, %s refuted, %s unknown\n' "$established" "$refuted" "$unknown"
    cat "$work/rows"
else
    echo 'No definition changes. No comparisons needed.'
fi
if [ "$both" = 0 ] && [ "$established" = 0 ]; then exit 1; fi
test "$refuted" = 0 && test "$unknown" = 0
