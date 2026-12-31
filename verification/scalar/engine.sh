# Private adapter for scalar and impact. The entry point sets here, both and json.
author="$here/../../apps/author/apace-author"
bin=${APACE_AUTHOR_BUILD:-"$here/../../apps/author/.build"}

if [ ! -x "$bin/scalar" ] || [ ! -x "$bin/author" ] || [ ! -x "$bin/compiler" ]; then
    echo "Build with $here/../../apps/author/build.sh PATH_TO_COMPILER_B first." >&2
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-scalar.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
# Use the same tools for both sides even if another build finishes meanwhile.
cp "$bin/author" "$bin/compiler" "$bin/scalar" "$work/"
if [ -x "$bin/byte-expand" ]; then cp "$bin/byte-expand" "$bin/byte-origin" "$work/"; fi
# The portable kit includes the process compiler and its exact reserved import.
# Copy both before inspecting either side of a comparison.
process_lib=$here/../../process/lib
if [ -x "$process_lib/compiler" ]; then
    cp "$process_lib/compiler" "$work/process-compiler"
else
    process_lib=$here/../../compiler/process
fi
cp "$process_lib/import.apace" "$work/import.apace"
export APACE_AUTHOR_BUILD="$work"

batch=0
unknown() {
    if [ "$batch" = 1 ]; then echo unknown; fi
    if [ "$json" = 1 ]; then
        printf '{"version":1,"status":"unknown","reason":"%s"}\n' "$1"
    else
        printf 'No verdict. %s\n' "$2"
    fi
    exit 1
}
fingerprint() {
    if command -v sha256sum >/dev/null; then
        digest=$(sha256sum < "$1") || return 1
    else
        digest=$(shasum -a 256 < "$1") || return 1
    fi
    printf '%s' "${digest%% *}"
}
# The whole program must compile, even when only one function is selected.
# Read by ID in the draft so a rename cannot select a different function.
check_program() {
    if [ "$1" = - ]; then cat > "$work/$2"; else cat < "$1" > "$work/$2"; fi
    # Only the private, already checked copy qualifies. A file path or a
    # matching label alone says nothing about what was actually compiled.
    if [ "$2" = draft ] && cmp -s "$work/base" "$work/draft"; then
        cp "$work/base.canon" "$work/draft.canon"
        draft=$base
        return
    fi
    "$author" canon "$work/$2" > "$work/$2.canon" ||
        unknown invalid_program "Cannot read the $2 program."
    # ID 1 is also a legal ordinary definition. Only the complete reserved
    # import at the start of the canonical stream selects process semantics.
    sed -n '2p' "$work/$2.canon" > "$work/prefix"
    profile=stream
    if cmp -s "$work/prefix" "$work/import.apace"; then profile=process; fi
    if [ "$2" = base ]; then
        base_profile=$profile
        if [ "$profile" = process ] && [ -f "$work/process-compiler" ]; then
            mv "$work/process-compiler" "$work/compiler"
        fi
    elif [ "$profile" != "$base_profile" ]; then
        unknown target_mismatch "Both versions must target the same execution environment."
    fi
    if [ "${preserve:-0}" = 1 ] && [ "$profile" = process ]; then
        unknown process "Caller preservation requires a pure program."
    fi
    if ! "$work/compiler" < "$work/$2.canon" > /dev/null 2> "$work/error"; then
        "$author" check "$work/$2" > /dev/null || :
        unknown invalid_program "Cannot compile the $2 program."
    fi
    snapshot=$(fingerprint "$work/$2")
    snapshot=s$snapshot
    if [ "$2" = base ]; then base=$snapshot; else draft=$snapshot; fi
}
select_function() {
    if [ "$batch" = 1 ]; then
        id=$2
        read -r name group < "$work/$1.parts/$id.list"
        [ "$name" != limit ] || unknown call_limit "Cannot collect the selected calls within 32 functions."
        test -n "$group"
        if [ "$group" != "$id" ]; then calls=' call'; fi
        # Split the validated list of @IDs in a private directory.
        (CDPATH='' cd "$work/$1.parts" && cat $group) > "$work/$1.group"
        return
    fi
    # canon prints exactly one definition per line, with ID and label first.
    awk -v target="$2" '
        ($1 == "(fn" || $1 == "(type") && ($2 == target || $4 == target ")") { print }
    ' "$work/$1.canon" > "$work/selected"
    case $(awk 'END { print NR }' "$work/selected") in
        0) unknown missing_target "The $1 program has no $2." ;;
        1) ;;
        *) unknown ambiguous_target "Several definitions are named $2. Use the ID from list." ;;
    esac
    awk '{ print $1, $2, $4 }' "$work/selected" > "$work/heading"
    read -r kind id name < "$work/heading"
    [ "$kind" = '(fn' ] || unknown not_function "Select a function."
    if grep -q '(call ' "$work/selected"; then
        awk -v target="$id" -f "$here/dependencies.awk" -f "$here/closure.awk" "$work/$1.canon" > "$work/$1.group" ||
            unknown call_limit "Cannot collect the selected calls within 32 functions."
        calls=' call'
    else
        cp "$work/selected" "$work/$1.group"
    fi
}

# A group encloses one selected function followed by its reachable helpers.
# A single leaf keeps its original one-record request.
emit_group() {
    awk '
        NR == 1 { head = $0; next }
        NR == 2 { print "("; print head }
        { print }
        END { if (NR == 1) print head; else print ")" }
    ' "$1"
}
run_worker() {
    extra=$calls
    if grep -q '(loop ' "$work/$1.group" ||
       { [ -n "$2" ] && grep -q '(loop ' "$work/draft.group"; }; then
        extra=' call loop range next stop finish'
    fi
    printf '(%s%s)\n' "$keywords" "$extra" > "$work/request"
    emit_group "$work/$1.group" >> "$work/request"
    if [ -n "$2" ]; then emit_group "$work/draft.group" >> "$work/request"; fi
    if [ "$(wc -c < "$work/request")" -gt 65536 ]; then
        unknown input_limit "The selected source exceeds the checker’s input limit."
    fi
    "$work/scalar" < "$work/request" > "$work/result" ||
        unknown checker_error "The checker stopped without a result."
    [ "$(wc -c < "$work/result")" -eq 452 ] ||
        unknown checker_error "The checker returned an incomplete response."
    # Both supported hosts are little-endian. Preserve every word and all count digits.
    od -An -v -tu4 "$work/result" > "$work/words"
}
report() {
    awk -v json="$json" -v target="$2" -v label="$3" -v base="$4" -v draft="$5" \
        -v checker="$checker" -v caller="$target" -v helper_side="$6" -v annotate="$batch" \
        -v directory="$work" \
        -f "$here/report.awk" "$1"
}
# Validate each dependency over its own domain before checking call instances.
# The group lists dependencies before their callers, apart from the root.
check_helpers() {
    awk 'NR > 1 { print $2, $4 }' "$work/$1.group" > "$work/helpers"
    while read -r dependency named; do
        # One immutable snapshot and one worker per side of this invocation.
        # A helper's closure and full-domain request depend only on its ID.
        # Keep the words for failed proofs so each caller gets its own report.
        entry=$work/$1.$dependency
        if [ -f "$entry.ok" ]; then continue; fi
        if [ ! -f "$entry.words" ]; then
            awk -v target="$dependency" -f "$here/dependencies.awk" -f "$here/closure.awk" "$work/$1.group" > "$work/helper.group"
            run_worker helper ''
            mv "$work/words" "$entry.words"
        fi
        report "$entry.words" "$dependency" "${named%)}" "$2" '' "$1" || exit $?
        : > "$entry.ok"
    done < "$work/helpers"
}

# Keyword atoms start at token 2. Keep this in sync with checker.apace.
keywords='bool u8 u32 true false result let if not and or eq le gt add sub band bor bxor bnot shl shr convert as use mul div rem'
checker=$(fingerprint "$work/scalar")
base=
draft=
compare_function() {
    calls=
    select_function base "$1"
    target=$id
    label=${name%)}
    if [ "$both" = 1 ]; then select_function draft "$target"; fi
    if [ -n "$calls" ]; then
        check_helpers base "$base"
        if [ "$both" = 1 ]; then check_helpers draft "$draft"; fi
    fi
    run_worker base "$draft"
    report "$work/words" "$target" "$label" "$base" "$draft" ''
}
