# Each probe is a fresh, compiler-checked scalar program. Validate all
# dependencies independently before inlining their calls in the root.
pin_translation() {
    # The proof and every diagnostic replay must use the same lowering.
    rules=$work/rules
    mkdir -p "$rules"
    cp "$here/../../apps/author/forms.awk" "$here/product.awk" "$here/structured.awk" "$here/probe.apace" "$rules/"
    printf '%s\n' "$checker" > "$rules/inputs"
    for file in forms.awk product.awk structured.awk probe.apace; do
        fingerprint "$rules/$file" >> "$rules/inputs"
    done
    translation=$(fingerprint "$rules/inputs")
}
lower_product() {
    awk -v id="$2" -v compare="$3" -v abstract="${4:-0}" -v signature="$work/$1.signature" \
        -v mode="${5:-}" -v label="${6:-}" -v side="$1" -v both="$both" -v json="$json" \
        -v projection="$work/projection" -v directory="$work" \
        -f "$rules/forms.awk" -f "$rules/product.awk" -f "$rules/structured.awk" \
        "$work/$1.types" "$work/$1.group"
}
project() {
    cp "$rules/probe.apace" "$work/$1.probe" || return 1
    lower_product "$@" >> "$work/$1.probe"
}
# The synthetic scalar contract checks classification codes. Read the
# user's guarantee from the selected canonical source instead.
product_guarantee() {
    awk -v selected="$2" '$2==selected {
        print (index($0," (ensure true)) (body ") ? "literal_true" : "expression")
        exit
    }' "$work/$1.group"
}
# Replay is diagnostic only. It can supply a source answer, never
# invalidate or establish the original obligation.
explain_product() {
    : > "$work/base.answer"
    : > "$work/draft.answer"
    replay_sides=
    case $(cat "$work/projection") in
        *'"reason":"ensure"'*|*'"reason":"body_fault"'*) replay_sides=$1 ;;
        *'"reason":"lost"'*) replay_sides=base ;;
        *'"reason":"gained"'*) replay_sides=draft ;;
        *'"reason":"returned"'*)
            if grep -Eq '"(before|after)":3' "$work/projection"; then replay_sides='base draft'; fi ;;
    esac
    for replay_side in $replay_sides; do
        if project "$replay_side" "$2" 0 0 replay; then
            "$here/check.sh" "$work/$replay_side.probe" "$2" --json > "$work/$replay_side.answer" || :
        fi
    done
    if ! lower_product "$1" "$2" 0 0 describe "$3" > "$work/explanation"; then
        if [ "$json" = 0 ]; then echo "$3 failed the structured check."; fi
        return 0
    fi
    cat "$work/explanation"
}
failed_helper() {
    if [ "$batch" = 1 ]; then echo unknown; fi
    helper_status=unknown
    helper_reason=projection
    if [ ! -s "$work/projection" ]; then
        echo null > "$work/projection"
        helper_reason=checker_error
    elif grep -q '"status":"unknown"' "$work/projection"; then
        helper_reason=$(sed -n 's/.*"reason":"\([a-z_]*\)".*/\1/p' "$work/projection")
    fi
    if grep -q '"status":"refuted"' "$work/projection"; then helper_status=refuted; fi
    if [ "$json" = 1 ]; then
        snapshot=$base
        if [ "$1" = draft ]; then snapshot=$draft; fi
        printf '{"version":1,"target":"%s","translation":"%s","status":"unknown","reason":"helper","side":"%s","helper":' "$target" "$translation" "$1"
        printf '{"target":"%s","label":"%s","snapshot":"%s",' "$2" "$3" "$snapshot"
        printf '"guarantee":"%s","status":"%s",' "$(product_guarantee "$1" "$2")" "$helper_status"
        if [ "$helper_status" = refuted ]; then explain_product "$@"
        else printf '"reason":"%s",' "${helper_reason:-projection}"; fi
        printf '"projection":%s}}\n' "$(cat "$work/projection")"
    else
        echo "No verdict on $label. Check the $1 helper $3 ($2)."
        if [ "$helper_status" = refuted ]; then explain_product "$@"
        else echo "Cannot establish this helper within the structured profile."; fi
    fi
    exit 1
}
# Independent equality tests can admit more assignments than real inputs.
# Only an established proof transfers. Never present an abstract assignment
# as a counterexample or use this to prove a requirement is satisfiable.
retry_equalities() {
    grep -q '"reason":"work_limit"' "$work/projection" &&
        project "$1" "$2" 0 1 &&
        "$here/check.sh" "$work/$1.probe" "$2" --json > "$work/abstract" &&
        mv "$work/abstract" "$work/projection"
}
product_side() {
    awk '$1=="(type"' "$work/$1.canon" > "$work/$1.types"
    awk 'NR>1 {print $2, $4}' "$work/$1.group" > "$work/deps"
    while read -r dep named; do
        echo null > "$work/projection"
        project "$1" "$dep" 0 || failed_helper "$1" "$dep" "${named%)}"
        "$here/check.sh" "$work/$1.probe" "$dep" --json > "$work/projection" ||
            retry_equalities "$1" "$dep" ||
            failed_helper "$1" "$dep" "${named%)}"
    done < "$work/deps"
    project "$1" "$target" "$both" || unknown projection "Cannot lower $label within the structured profile."
}
product() {
    calls=
    pin_translation
    select_function base "$1"
    target=$id
    label=${name%)}
    product_side base
    set -- "$work/base.probe" "$target"
    if [ "$both" = 1 ]; then
        select_function draft "$target"
        product_side draft
        cmp -s "$work/base.signature" "$work/draft.signature" ||
            unknown interface "The draft has a different signature."
        set -- "$@" "$work/draft.probe"
    fi
    rc=0
    extra=
    "$here/check.sh" "$@" --json > "$work/projection" || rc=$?
    if [ "$rc" = 1 ] && [ "$both" = 0 ] && retry_equalities base "$target"; then
        rc=0
        extra='"abstract_equalities":true,'
    fi
    case $rc in
        0) verdict=established ;;
        1) if grep -q '"status":"refuted"' "$work/projection"; then verdict=refuted
           else
               reason=$(sed -n 's/.*"reason":"\([a-z_]*\)".*/\1/p' "$work/projection")
               unknown "${reason:-projection}" "The scalar proof did not finish (${reason:-projection})."
           fi ;;
        *) unknown checker_error "The checker stopped without a result." ;;
    esac
    guarantee=$(product_guarantee base "$target")
    if [ "$batch" = 1 ]; then echo "$verdict $guarantee"; fi
    if [ "$verdict" = refuted ]; then
        side=base
        if grep -Eq '"side":"draft"|"reason":"gained"' "$work/projection"; then side=draft; fi
    fi
    if [ "$json" = 1 ]; then
        printf '{"version":1,"target":"%s","label":"%s","base":"%s",' "$target" "$label" "$base"
        printf '"translation":"%s",' "$translation"
        printf '"guarantee":"%s",' "$guarantee"
        if [ "$both" = 1 ]; then
            printf '"draft":"%s","guarantee_after":"%s",' "$draft" "$(product_guarantee draft "$target")"
        fi
        printf '"status":"%s",%s' "$verdict" "$extra"
        if [ "$verdict" = refuted ]; then
            if grep -q '"side":' "$work/projection"; then printf '"side":"%s",' "$side"; fi
            explain_product "$side" "$target" "$label"
        fi
        printf '"projection":%s}\n' "$(cat "$work/projection")"
    elif [ "$rc" != 0 ]; then
        explain_product "$side" "$target" "$label"
    elif [ "$both" = 1 ]; then
        echo "$label preserves admission, allowed results and answers."
    elif [ "$guarantee" = literal_true ]; then
        echo "$label has no faults on admitted inputs. The guarantee permits every result."
    else
        echo "$label satisfies its contract on every admitted input."
    fi
    return "$rc"
}
