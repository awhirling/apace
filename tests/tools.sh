#!/bin/sh
# Exercise a moved installation outside the checkout. Nothing should find
# the calling test runner's compiler, workers or task records by accident.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 1 ] || [ ! -f "$1" ] || [ ! -x "$1" ]; then
    echo "Usage: $0 PATH_TO_COMPILER_B" >&2
    exit 2
fi
case $1 in /*) b=$1 ;; *) b=$PWD/$1 ;; esac
root=$(CDPATH='' cd -P "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-tools.XXXXXXXX")
work=$(CDPATH='' cd -P "$work" && pwd)
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work"
export APACE_AUTHOR_BUILD="$work/unrelated" APACE_TASK_DIR="$work/issuer records"
mkdir "my project"
if "$root/apps/build.sh" "$b" "my project" > out 2> err; then exit 1; fi
test -d "my project"
# Use our own failing tool. A relocated macOS system executable can be
# rejected at launch, before it has a chance to report a build failure.
cat > failing-compiler <<'EOF'
#!/bin/sh
set -eu
printf '%s\n' "$0" > "$attempt"
exit 1
EOF
chmod 700 failing-compiler
if attempt="$work/attempt" "$root/apps/build.sh" "$work/failing-compiler" broken > out 2> err; then exit 1; fi
grep -Fxq "$work/failing-compiler" "$work/attempt"
grep -Fq 'Could not compile the authoring tool.' err
test ! -e broken
test "$("$root/apps/build.sh" "$b" original)" = "$work/original"
mv original "moved tools"
export PATH="$work/moved tools/bin:$PATH"
cmp "$b" "$work/moved tools/lib/process/b"
cd "my project"
cp "$root/docs/fixtures/reverse.apace" reverse
cp "$root/compiler/process/show.draft" show.draft
cp "$root/verification/scalar/tests/impact.apace" helpers
cp "$root/verification/tests/changed.apace" bug
cp "$root/verification/fixtures/a.apace" fixed

apace-author check reverse
mkdir split
sed -n '1,2p' reverse > split/left.apace
tail -n 1 reverse > split/right.apace
apace-author focus split exchange --outline > view
base=$(awk 'NR==1 {print $2}' view)
echo '(at src 0)' | apace-author replace split exchange 0.2 "$base" --out "fresh tree"
apace-author canon "fresh tree" > recovered
cmp reverse recovered
apace-author prove reverse reverse_input
apace-author package "$root/apps/package/example" +std_bounds +std_sequence +std_binary > linked
apace-author prove linked encode_u32_le
apace-author build linked reader
printf 'xy\000z' | ./reader > answer
printf '\002\000\000\000' | cmp - answer
apace-author build reverse "stream program"
printf ab | "./stream program" > actual
printf ba | cmp - actual
apace-process --init show.draft > show.apace
# A moved kit can validate the source without the runtime object used for linking.
mv "../moved tools/lib/process/lib/host.o" host.o
apace-process --check show.apace
mv host.o "../moved tools/lib/process/lib/host.o"
apace-process show.apace show
./show reverse > actual
cmp reverse actual
apace-author init "$root/apps/author/tests/layout.draft" > layout
apace-author check layout
apace-process --init "$root/compiler/c/collections/reverse.draft" > vector.apace
apace-process --heap-bytes 15872 vector.apace "reverse argument"
test "$("./reverse argument" hello)" = olleh
apace-inspect show > inspection
grep -Eq '^(Mach-O|ELF)' inspection
apace-apx reverse image
apace-apx --check reverse image
apace-inspect image > inspection
grep -q '^APX 0' inspection

apace-author scalar helpers low_bits > result
grep -Fq '256 admitted inputs' result
apace-author scalar helpers --all > result
grep -Fq '5 established, 0 refuted, 0 unknown' result
apace-author focus helpers low_bits > focus
rev=$(awk 'NR == 1 {print $2}' focus)
printf '(change %s (set low_bits (body (rem n 16))))\n' "$rev" |
    apace-author change helpers > draft
apace-author reconcile helpers helpers draft > candidate
cmp candidate draft
task=$(printf '(task mask (base %s) (mode develop) (write low_bits body) (preserve exports))\n' "$rev" |
    apace-author issue helpers)
printf '(change %s (task %s) (set low_bits (body (rem n 16))))\n' "$rev" "$task" |
    apace-author verify helpers "$task" > candidate
cmp candidate draft
"$root/verification/scalar/tests/callers.sh" 4 mask > mask
"$root/verification/scalar/tests/callers.sh" 4 equivalent > equivalent
apace-author impact --preserve mask equivalent --json > result
grep -Fq '"preserved":3,"established":1,"refuted":0,"unknown":0' result

# A scalar helper in a large process should use the same compilation limits
# as its executable. An import change cannot switch targets during comparison.
{
    cat show.apace
    apace-author canon helpers | grep -F '(label low_bits)'
    sed 's/268423120/150000000/g' "$root/compiler/process/linux/tests/reserve.apace"
} > large-process
apace-process --check large-process
apace-author scalar large-process low_bits > result
grep -Fq '256 admitted inputs' result
apace-author focus large-process low_bits > focus
rev=$(awk 'NR == 1 {print $2}' focus)
printf '(change %s (set low_bits (body (rem n 16))))\n' "$rev" |
    apace-author change large-process > large-draft
apace-author impact large-process large-draft --json > result
grep -Fq '"established":1,"refuted":0,"unknown":0' result
if apace-author impact --preserve large-process large-draft --json > result; then exit 1; fi
grep -Fq '"reason":"process"' result
if printf '(task mask (base %s) (mode develop) (write low_bits body) (preserve exports))\n' "$rev" |
   apace-author issue large-process > result 2> error; then exit 1; fi
test ! -s result
grep -Fq 'pure program' error
apace-author reconcile large-process large-process large-draft > combined
cmp combined large-draft
reject_cross_target() {
    rc=0
    apace-author impact "$1" "$2" --json > result || rc=$?
    test "$rc" = 1
    grep -Fq '"reason":"target_mismatch"' result
}
reject_cross_target helpers large-process
reject_cross_target large-process helpers
if apace-author scalar large-process system --json > result; then exit 1; fi
grep -Fq '"status":"unknown"' result

# Include the separate adoption driver and both of its report readers.
apace-author list bug > index
rev=$(awk 'NR == 1 {print $2}' index)
task=$(apace-author issue bug <<EOF
(task repair (base $rev) (mode develop)
  (write plan_write contract body) (preserve exports))
EOF
)
test -f "$APACE_TASK_DIR/$task"
apace-author diff bug fixed --json > report
decision=$(apace-author adopt bug fixed "$task" "$(cut -d '"' -f 6 report)")
apace-author verify bug "$task" --adopt "$decision" > verdict <<EOF
(change $rev (task $task)
  (set plan_write
    (contract (in (size u8) (sent u8) (count u8)) (out (option u8))
      (require (le sent size))
      (ensure (eq result (if (le (sum sent count) size) (some (add sent count)) none)))))
  (set plan_write (body (call step size sent count))))
EOF
"$root/verification/recovery/run.sh" "$work/moved tools"
test ! -e "$APACE_AUTHOR_BUILD"
echo 'Relocated author, verification, process, APX and inspector tools passed.'
