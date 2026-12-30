#!/bin/sh
# Build a private worker request from the same canonical bytes compiler B checked.
set -eu
umask 077
export LC_ALL=C
here=$(CDPATH='' cd -P "$(dirname "$0")" && pwd)
author="$here/../../apps/author/apace-author"
bin=${APACE_AUTHOR_BUILD:-"$here/../../apps/author/.build"}

usage() {
    echo 'Usage: apace-author scalar FILE TARGET [DRAFT] [--json]' >&2
    exit 2
}
json=0
both=0
case $# in
    2) ;;
    3) if [ "$3" = --json ]; then json=1; else both=1; fi ;;
    4) [ "$4" = --json ] || usage; json=1; both=1 ;;
    *) usage ;;
esac
case $2 in ''|*[!a-z0-9_@]*|[0-9]*) usage ;; esac
if [ "$both" = 1 ] && [ "$1" = - ] && [ "$3" = - ]; then usage; fi
if [ ! -x "$bin/scalar" ] || [ ! -x "$bin/author" ] || [ ! -x "$bin/compiler" ]; then
    echo "Build with $here/../../apps/author/build.sh PATH_TO_COMPILER_B first." >&2
    exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-scalar.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
# Use the same tools for both sides even if another build finishes meanwhile.
cp "$bin/author" "$bin/compiler" "$bin/scalar" "$work/"
export APACE_AUTHOR_BUILD="$work"

unknown() {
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
select_function() {
    if [ "$1" = - ]; then cat > "$work/$2"; else cat < "$1" > "$work/$2"; fi
    "$author" canon "$work/$2" > "$work/canon" ||
        unknown invalid_program "Cannot read the $2 program."
    if ! "$work/compiler" < "$work/canon" > /dev/null 2> "$work/error"; then
        "$author" check "$work/$2" > /dev/null || :
        unknown invalid_program "Cannot compile the $2 program."
    fi
    # canon prints exactly one definition per line, with ID and label first.
    awk -v target="$3" '
        ($1 == "(fn" || $1 == "(type") && ($2 == target || $4 == target ")") { print }
    ' "$work/canon" > "$work/selected"
    case $(awk 'END { print NR }' "$work/selected") in
        0) unknown missing_target "The $2 program has no $3." ;;
        1) ;;
        *) unknown ambiguous_target "Several definitions are named $3. Use the ID from list." ;;
    esac
    awk '{ print $1, $2, $4 }' "$work/selected" > "$work/heading"
    read -r kind id name < "$work/heading"
    [ "$kind" = '(fn' ] || unknown not_function "Select a function."
    if grep -q '(call ' "$work/selected"; then
        awk -v target="$id" -f "$here/closure.awk" "$work/canon" > "$work/$2.group" ||
            unknown call_limit "Cannot collect the selected calls within 32 functions."
        calls=' call'
    else
        cp "$work/selected" "$work/$2.group"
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
run_check() {
    printf '(%s%s)\n' "$keywords" "$calls" > "$work/request"
    emit_group "$work/$1.group" >> "$work/request"
    if [ -n "$5" ]; then emit_group "$work/draft.group" >> "$work/request"; fi
    if [ "$(wc -c < "$work/request")" -gt 65536 ]; then
        unknown input_limit "The selected source exceeds the checker’s input limit."
    fi
    "$work/scalar" < "$work/request" > "$work/result" ||
        unknown checker_error "The checker stopped without a result."
    [ "$(wc -c < "$work/result")" -eq 236 ] ||
        unknown checker_error "The checker returned an incomplete response."
    # Both supported hosts are little-endian. Preserve every word and all count digits.
    od -An -v -tu4 "$work/result" > "$work/words"
    awk -v json="$json" -v target="$2" -v label="$3" -v base="$4" -v draft="$5" \
        -v checker="$checker" -v caller="$target" -v helper_side="$6" \
        -f "$here/report.awk" "$work/words"
}
# Validate each dependency over its own domain before checking call instances.
# The group lists dependencies before their callers, apart from the root.
check_helpers() {
    awk 'NR > 1 { print $2, $4 }' "$work/$1.group" > "$work/helpers"
    while read -r dependency named; do
        awk -v target="$dependency" -f "$here/closure.awk" "$work/$1.group" > "$work/helper.group"
        run_check helper "$dependency" "${named%)}" "$2" '' "$1"
    done < "$work/helpers"
}

# Keyword atoms start at token 2. Keep this in sync with checker.apace.
keywords='bool u8 u32 true false result let if not and or eq le gt add sub band bor bxor bnot shl shr convert as use mul div rem'
calls=
select_function "$1" base "$2"
target=$id
label=${name%)}
base=s$(fingerprint "$work/base")
draft=
if [ "$both" = 1 ]; then
    select_function "$3" draft "$target"
    draft=s$(fingerprint "$work/draft")
fi
checker=$(fingerprint "$work/scalar")
if [ -n "$calls" ]; then
    check_helpers base "$base"
    if [ "$both" = 1 ]; then check_helpers draft "$draft"; fi
fi
run_check base "$target" "$label" "$base" "$draft" ''
