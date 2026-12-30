#!/bin/sh
# Interrupt real Apace checkpoints in a disposable build. The regular binary
# performs every recovery, retry and damage check against the same store.
set -eu
umask 077
export LC_ALL=C
if [ "$#" != 3 ] || [ ! -x "$1/apace-process" ] || [ ! -f "$2" ] || [ ! -x "$3" ]; then
    echo "Usage: $0 PROCESS_TOOLS CANONICAL_SOURCE ACCORD" >&2
    exit 2
fi
tools=$1
source=$2
case $3 in */*) accord=$3 ;; *) accord=./$3 ;; esac
export APACE_AUTHOR_BUILD="$tools/lib"
author=$tools/lib/apace-author
tmp=$(mktemp -d "${TMPDIR:-/tmp}/accord-recovery.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
tmp=$(CDPATH='' cd -P "$tmp" && pwd)

# In this test only, the last digit of the note path selects an interruption.
# Emit that digit to stderr, then fault before cleanup or a receipt. Require
# both the marker and status 70 to distinguish the probe from unrelated faults.
"$author" focus "$source" hist_commit > "$tmp/focus"
base=$(awk 'NR == 1 { print $2 }' "$tmp/focus")
printf '(change %s\n' "$base" > "$tmp/change"
cat >> "$tmp/change" <<'APACE'
(add (fn recovery_stop (export)
  (contract (in (point u8)) (out bool) (require true) (ensure true))
  (body
    (let arg (call io_arg (sub (call io_argc) (u32 1)))
    (let digit (add 48 point)
      (if (eq digit (at (first arg) (sub (second arg) (u32 1))))
        (and (call io_write (u32 2) (put (fill u8 8192 0) 0 digit) (u32 1))
             (eq (convert u8 (u32 256)) 0))
        true))))))
APACE
# Change only these four function bodies. An absent or ambiguous site is
# an error. The two rename branches publish a directory and a file respectively.
awk '
function replace(old, new,   i, rest) {
    i = index(body, old)
    rest = substr(body, i + length(old))
    if (!i || index(rest, old)) exit 1
    body = substr(body, 1, i-1) new rest
}
function before(expr, n) {
    replace(expr, "(let probe (call recovery_stop " n ") " expr ")")
}
$4 ~ /^(hist_commit|ct_stage|ct_publish|ct_replace)\)$/ {
    fn = substr($4, 1, length($4)-1)
    if (++seen[fn] != 1 || !index($0, "(body ")) exit 1
    body = substr($0, index($0, "(body "))
    if (fn == "hist_commit") {
        before("(call hr_encode project event)", 1)
        before("(call ac_commit dir project image n key (second saved))", 2)
        before("(call ac_remember dir project image n key)", 6)
    } else if (fn == "ct_stage") {
        before("(call io_sync dir)", 3)
    } else if (fn == "ct_publish") {
        move = "(call io_move dir pending dir name (u32 2))"
        replace(move, "(and (call recovery_stop 4) (and " move " (call recovery_stop 5)))")
    } else {
        replace("(call io_move stage ", "(call io_move (let probe (call recovery_stop 4) stage) ")
        before("(call io_sync target)", 5)
    }
    print "(set " fn " " body
    count++
}
END { if (count != 4) exit 1; print ")" }
' < "$source" >> "$tmp/change" || { echo 'Review the checkpoint interruption sites.' >&2; exit 1; }
"$author" change "$source" < "$tmp/change" > "$tmp/interrupted.apace"
"$tools/apace-process" --canonical "$tmp/interrupted.apace" "$tmp/interrupt"

db=$tmp/store
objects=$db/objects
mkdir "$db" "$tmp/tree"
project=$("$accord" id)
author_id=$("$accord" id)
directory=$objects/.checkpoints-$project
catalog=$directory/catalog
empty=$("$accord" snapshot "$db" "$tmp/tree")
printf '\000tracked\377\n' > "$tmp/tree/blob"
next=$("$accord" snapshot "$db" "$tmp/tree" --file blob)
reject() {
    rc=0
    "$accord" "$@" > "$tmp/out" 2> "$tmp/error" || rc=$?
    if [ "$rc" -ne 1 ] || [ -s "$tmp/out" ] || [ ! -s "$tmp/error" ]; then
        echo "Expected a refusal for $*" >&2
        exit 1
    fi
}
checkpoint() {
    "$1" checkpoint "$db" "$project" "$snapshot" --parent "$parent" \
        --event "$event" --author "$author_id" --note "$2"
}
interrupt() {
    case $1 in
        note) step=1 ;; record) step=2 ;; staged) step=3 ;;
        before-rename) step=4 ;; renamed) step=5 ;; synced) step=6 ;;
        *) exit 1 ;;
    esac
    cp "$tmp/note" "$tmp/note-$step"
    printf '%s' "$step" > "$tmp/expected"
    status=0
    checkpoint "$tmp/interrupt" "$tmp/note-$step" > "$tmp/lost" 2> "$tmp/marker" || status=$?
    if [ "$status" != 70 ] || [ -s "$tmp/lost" ] || ! cmp -s "$tmp/marker" "$tmp/expected"; then
        echo "Missed interruption at $1." >&2
        cat "$tmp/marker" >&2
        exit 1
    fi
}
lost_reply() {
    interrupt "$1"
    "$accord" receipt "$db" "$project" "$event" > "$tmp/receipt"
    cat "$catalog" > "$tmp/published"
    checkpoint "$accord" "$tmp/note" > "$tmp/retry"
    cmp "$tmp/receipt" "$tmp/retry"
    cmp "$catalog" "$tmp/published"
}
stages=0
publish() {
    event=$("$accord" id)
    printf '%s' "$1" > "$tmp/note"
    note=$("$accord" key "$tmp/note")
    printf '(revision 0 (project %s) (event %s) (parent %s) (snapshot %s) (author %s) (%s) (checkpoint %s))\n' \
        "$project" "$event" "$parent" "$snapshot" "$author_id" "$1" "$note" > "$tmp/record"
    revision=$("$accord" key "$tmp/record")
    if [ "$parent" != none ]; then cp "$catalog" "$tmp/previous"; fi
    for phase in note record staged before-rename; do
        interrupt "$phase"
        cmp "$objects/$note" "$tmp/note"
        if [ "$phase" = note ]; then
            test ! -e "$objects/$revision"
        else
            cmp "$objects/$revision" "$tmp/record"
        fi
        case $phase in staged|before-rename) stages=$((stages + 1)) ;; esac
        found=0
        for file in "$objects"/.stage-history-*/catalog; do
            if [ -f "$file" ]; then found=$((found + 1)); fi
        done
        test "$found" -eq "$stages"
        test "$("$accord" head "$db" "$project")" = "$parent"
        reject receipt "$db" "$project" "$event"
        if [ "$parent" = none ]; then
            test ! -e "$directory"
        else
            cmp "$catalog" "$tmp/previous"
        fi
    done
    lost_reply renamed
    test "$("$accord" head "$db" "$project")" = "$revision"
    test "$("$accord" resolve "$db" "$project" "$revision")" = "$snapshot"
}
parent=none
snapshot=$empty
publish start
first=$revision
first_note=$note
parent=$first
snapshot=$next
publish edit
second=$revision
parent=$second
event=$("$accord" id)
printf 'unchanged' > "$tmp/note"
lost_reply synced
grep -Fq '"status":"unchanged"' "$tmp/retry"
test "$("$accord" head "$db" "$project")" = "$second"
"$accord" log "$db" "$project" > "$tmp/log"
test "$(wc -l < "$tmp/log")" -eq 2
echo 'Interrupted publication and lost checkpoint replies passed.'

# A missing catalog and an invalid catalog both block reads and writes.
reject snapshot "$db" "$directory" --file catalog
reject checkout "$db" "$next" "$directory/recovered"
reject_write() {
    reject checkpoint "$db" "$project" "$empty" --author "$author_id" \
        --event "$("$accord" id)" --parent "$1"
}
mv "$catalog" "$tmp/good"
reject head "$db" "$project"
reject_write none
ln -s "$tmp/good" "$catalog"
reject log "$db" "$project"
rm "$catalog"
sed '$d' "$tmp/good" > "$catalog"
reject head "$db" "$project"
reject_write "$second"

# Recompute all object keys and the catalog checksum so rejection depends
# on record grammar and history rules, even with a warm verification cache.
forged() {
    {
        printf '(checkpoints 0 %s)\n' "$project"
        printf '%s\n' "$@"
    } > "$tmp/payload"
    "$accord" key "$tmp/payload" > "$catalog"
    cat "$tmp/payload" >> "$catalog"
    reject log "$db" "$project"
    reject verify-history "$db" "$project" --full
}
changed_record() {
    "$accord" get "$db" "$1" > "$tmp/original"
    sed "$2" "$tmp/original" > "$tmp/changed"
    if cmp -s "$tmp/original" "$tmp/changed"; then exit 1; fi
    "$accord" put "$db" "$tmp/changed"
}
forged "$second"
forged "$first" "$second" "$first"
bad=$(changed_record "$first" "s/$project/$author_id/")
forged "$bad"
bad=$(changed_record "$first" 's/(checkpoint /(accepted /')
forged "$bad"
bad=$(changed_record "$first" 's/(start)/(edit)/')
forged "$bad"
bad=$(changed_record "$second" "s/$next/$empty/")
forged "$first" "$bad"
bad=$(changed_record "$second" "s/$first/$second/;s/(edit)/(restore $first)/;s/(event @[^)]*)/(event $("$accord" id))/")
forged "$first" "$second" "$bad"
rm "$catalog"
mv "$tmp/good" "$catalog"

blob=$("$accord" key "$tmp/tree/blob")
for object in "$first" "$first_note" "$blob"; do
    mv "$objects/$object" "$tmp/held"
    reject log "$db" "$project"
    grep -Fq "$object" "$tmp/error"
    reject_write "$second"
    mv "$tmp/held" "$objects/$object"
done
"$accord" log "$db" "$project" > "$tmp/restored"
cmp "$tmp/log" "$tmp/restored"
echo 'Missing, damaged and inconsistent history rejection passed.'
