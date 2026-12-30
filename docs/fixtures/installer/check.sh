#!/bin/sh
# Compile only the local Apace model. The release under study stays inert.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/installer
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
work=$(mktemp -d "${TMPDIR:-/tmp}/installer-model.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

apps/author/apace-author canon "$dir/model.apace" > "$work/program"
"$bin/compiler" < "$work/program" > "$work/model"
case $(uname -s) in
    Darwin)
        mv "$work/model" "$work/model.o"
        xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
            "$work/model.o" -o "$work/model" ;;
esac
chmod 700 "$work/model"

check() {
    printf '%s' "$1" | "$work/model" > "$work/result"
    printf '%s' "$2" > "$work/expected"
    if ! cmp -s "$work/expected" "$work/result"; then
        printf '%s expected %s, got %s\n' "$1" "$2" "$(cat "$work/result")" >&2
        exit 1
    fi
}

# Restart drops preparation. A committed installation survives a lost reply.
check ''        1----0
check C         1----0
check P         1P---5
check PA        1P---5
check PXC       1----0
check PC        1-I--5
check PCXC      1-I--5
check PCRC      1----0

# The same withdrawal before commit, before admission and during a call.
check PWC       2----0
check PCWA      2-I--5
check PCAWX     2-IA-5
check PCAWFA    2-I--5
check PCWRPC    2----0

# Three objects also belong to a separate build. A live call keeps all five.
check BPCR      1---B3
check BPCARX    1--AB5
check BPCARXF   1---B3
check BPCARXFU  1----0
check BPCARU    1--A-5
check BPCARUF   1----0
printf 'Installer model passed restart, withdrawal and retention cases.\n'
