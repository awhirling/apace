#!/bin/sh
# Only the Apace model executes. No APX loader or stream access is required.
set -eu
umask 077
export LC_ALL=C
dir=docs/fixtures/host
bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
work=$(mktemp -d "${TMPDIR:-/tmp}/host-model.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

apps/author/apace-author canon "$dir/writer.apace" > "$work/program"
"$bin/compiler" < "$work/program" > "$work/writer"
case $(uname -s) in
    Darwin)
        mv "$work/writer" "$work/writer.o"
        xcrun clang -arch arm64 -mmacosx-version-min=11.0 -Wl,-adhoc_codesign \
            "$work/writer.o" -o "$work/writer" ;;
esac
chmod 700 "$work/writer"

check() {
    printf '%s' "$1" | "$work/writer" > "$work/result"
    printf '%b' "$2" > "$work/expected"
    if ! cmp -s "$work/expected" "$work/result"; then
        printf 'Unexpected writer state or stream after %s\n' "$1" >&2
        diff -u "$work/expected" "$work/result" >&2 || :
        exit 1
    fi
}

# Pausing closes starts. Transfer must also wait for the original commit.
check ''            '1-R000'
check PS            '1PR000'
check 'S?S'         '1-P006'
check SPH           '1PP006'
check SP3H          '1PA000ok='
check SPH33HKH      '2-R030ok='
check SPH33HKHSGT   '2-P033ok='
check SPH33HKHSGTBBKNS3KS6K '2-E200ok=12\nok=13\n'
check S6KSP6KH      '2-E200ok=12\nok=13\n'

# A blocked reply and a readiness observation may straddle commit or transfer.
check S3KSBKPHgtS   '2-W030ok='
check S3KSBKPHgtNS  '2-P033ok='
check S3KSBNKS      '1-P033ok='
check S3KS4K3KS     '1-Q033ok='
check S0K           '1-Q006'

# A wider slot fails. Revocation prevents another submission and preserves settlement.
check S3KPU         '1PR030ok='
check S3KPUOS       '1-P033ok='
check VS            '1-D000'
check VSK           '1-F000'
check SC            '1-C000'
check SCK           '1-F000'
check SV3KS         '1-D030ok='
check SV3KSK        '1-F030ok='
check SPV3KHS       '1PR030ok='

# Every pair of positive partitions, with a handover during each possible advance.
check '*'           '7168'
printf 'Host model passed 7,168 handover schedules and the focused cases.\n'
