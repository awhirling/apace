#!/bin/sh
# Exercise the applications, verification tools and executable examples
# against the supplied compiler. Do not touch an installed author's tasks.
set -eu
umask 077
export LC_ALL=C
usage() {
    echo "Usage: $0 PATH_TO_COMPILER_B [author|inspect|apx|verification|examples|conformance|process|tools] ..." >&2
    exit 2
}
[ "$#" -ge 1 ] || usage
case $1 in
    /*) compiler=$1 ;;
    *) compiler=$PWD/$1 ;;
esac
shift
if [ "$#" = 0 ]; then set -- author inspect apx verification examples conformance; fi
for suite do
    case $suite in
        author|inspect|apx|verification|examples|conformance|process|tools) ;;
        *) usage ;;
    esac
done
TMPDIR=${TMPDIR:-/tmp}
case $TMPDIR in /*) ;; *) TMPDIR=$PWD/$TMPDIR ;; esac
export TMPDIR
cd "$(dirname "$0")/.."
work=$(mktemp -d "$TMPDIR/apace-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
export APACE_AUTHOR_BUILD="$work/tools" APACE_TASK_DIR="$work/tasks"
apps/author/build.sh "$compiler"
for suite do
    printf '\nRunning %s\n' "$suite"
    case $suite in
        author)
            apps/author/tests/run.sh
            apps/author/tests/rebase.sh
            apps/package/tests/run.sh
            verification/adoption/tests.sh ;;
        inspect) apps/inspect/tests/run.sh ;;
        tools) tests/tools.sh "$compiler" ;;
        process)
            tools=$(mktemp -d "$work/process.XXXXXXXX")/tools
            compiler/process/build.sh "$compiler" "$tools"
            compiler/process/tests/run.sh "$compiler" "$tools"
            apps/inspect/tests/process.sh "$tools"
            case $(uname -s)-$(uname -m) in
                Darwin-arm64) compiler/process/macos/tests/run.sh "$compiler" ;;
                Linux-x86_64) compiler/process/linux/tests/run.sh "$tools/lib/compiler" ;;
            esac ;;
        apx)
            apx=$(mktemp -d "$work/images.XXXXXXXX")/tools
            compiler/apx/build.sh "$apx"
            apps/inspect/build.sh "$apx/apace-inspect"
            compiler/apx/tests/run.sh "$apx" ;;
        conformance)
            compiler/conformance/run.sh "$compiler"
            verification/execution/run.sh ;;
        verification)
            verify=$(mktemp -d "$work/verification.XXXXXXXX")
            cp "$work/tools/check" "$verify/check"
            for tool in evaluate tests/oracle; do
                name=${tool##*/}
                cat verification/core.apace "verification/$tool.apace" > "$work/$name.apace"
                apps/author/apace-author build "$work/$name.apace" "$verify/$name"
            done
            sh verification/tests/run.sh "$verify"
            verification/scalar/tests/run.sh
            verification/scalar/tests/product.sh
            verification/scalar/tests/application.sh
            verification/translation/run.sh ;;
        examples)
            # The release and host proofs rerun their own prerequisites.
            for example in trust release service service-release installer host provider host-evidence recovery; do
                echo "Checking $example"
                sh "docs/fixtures/$example/check.sh"
            done ;;
    esac
done
echo 'All requested suites passed.'
