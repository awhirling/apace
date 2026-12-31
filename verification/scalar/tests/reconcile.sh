#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/apace-reconcile-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
a=apps/author/apace-author
src=verification/scalar/tests/impact.apace
"$a" focus "$src" low_bits > "$work/focus"
base=$(awk 'NR==1{print $2}' "$work/focus")
make_draft() { printf '(change %s %s)\n' "$base" "$2" | "$a" change "$src" > "$work/$1"; }
has() { grep -Fq "$1" "$work/err" || { cat "$work/err" >&2; exit 1; }; }
reject() {
    if "$a" reconcile "$src" "$work/$1" "$work/$2" > "$work/out" 2> "$work/err"; then
        echo "Unexpectedly reconciled $1 with $2" >&2
        exit 1
    fi
    test ! -s "$work/out"
    has "$3"
}
make_draft proposed '(set low_bits (body (rem n 16)))'
make_draft changed '(set low_bits (body (band n 31)))'
make_draft rename '(set low_bits (label nibble))'
make_draft both '(set low_bits (label nibble)) (set low_bits (body (rem n 16)))'
"$a" reconcile "$src" "$work/rename" "$work/proposed" > "$work/out" 2> "$work/err"
cmp "$work/both" "$work/out"
has 'Original proposal.  4 established'
has 'Combined draft.  4 established'
"$a" reconcile "$src" "$work/proposed" - < "$work/rename" > "$work/out" 2> "$work/err"
cmp "$work/both" "$work/out"
"$a" reconcile "$src" - "$work/proposed" < "$work/both" > "$work/out" 2> "$work/err"
cmp "$work/both" "$work/out"
has 'No definition changes.'
reject changed proposed 'Conflict in low_bits @205505bee55b2e52c782e54d7bf383bb'
reject changed changed 'Answers changed  128'
has 'Original proposal.  Cannot establish preservation.'
# A valid refactor at the base replaces a call with its old definition.
# The new width makes the inlined version wrong for two functions.
make_draft inline '(set selected (body (gt (band n 15) 0)))'
reject changed inline 'Combined draft.  Cannot establish preservation.'
has 'Original proposal.  2 established'
has 'Answers changed  8'
has 'Example  (16, true)  true -> false'

# A scoped rebase must also recheck composition at the current head,
# even when the existing and proposed writes affect different bodies.
export APACE_TASK_DIR="$work/tasks"
task=$(printf '(task inline (base %s) (mode develop) (write selected body) (preserve exports))\n' "$base" |
    "$a" issue "$src")
printf '(change %s (task %s) (set selected (body (gt (band n 15) 0))))\n' "$base" "$task" > "$work/scoped"
"$a" verify "$src" "$task" < "$work/scoped" > "$work/out" 2> "$work/err"
cmp "$work/inline" "$work/out"
if "$a" rebase "$src" "$work/changed" "$task" < "$work/scoped" > "$work/out" 2> "$work/err"; then exit 1; fi
test ! -s "$work/out"
has 'Current head.'
has 'Answers changed  8'

# Every new caller at the head is included, even when referenced by an
# alias, named just like a different definition or outside the profile.
make_draft more '(add (fn extra (export) (contract (in (x u8)) (out u8) (require true) (ensure true))
    (body (use short low_bits) (call short x)))) (set low_bits (label enabled))'
"$a" reconcile - "$work/more" "$work/proposed" < "$src" > "$work/out" 2> "$work/err"
has 'Combined draft.  5 established'
grep -Fq '(label extra)' "$work/out"
grep -Fq '(body (rem n 16))' "$work/out"
make_draft small '(add (fn other (export)
    (contract (in (x u8)) (out (array u8 1)) (require true) (ensure true))
    (body (put (bytes 1 "") 0 (call low_bits x)))))'
"$a" reconcile "$src" "$work/small" "$work/proposed" > "$work/out" 2> "$work/err"
has 'Combined draft.  5 established'
make_draft outside '(add (fn other (export)
    (contract (in (x u8)) (out (array u8 1024)) (require true) (ensure true))
    (body (fill u8 1024 (call low_bits x)))))'
reject outside proposed 'other  dependent  unknown'
reject rename outside 'New definition.'
# A type can remain unchanged in all three programs. It cannot be edited.
make_draft record '(add (type extra (shape (record (x u8)))))'
"$a" focus "$work/record" low_bits > "$work/focus"
key=$(awk 'NR==1{print $2}' "$work/focus")
printf '(change %s (set low_bits (body (rem n 16))))\n' "$key" |
    "$a" change "$work/record" > "$work/with-record"
"$a" reconcile "$work/record" "$work/record" "$work/with-record" > "$work/out" 2> "$work/err"
cmp "$work/with-record" "$work/out"
# Changing a helper's contract can invalidate the composition.
make_draft narrow '(set low_bits (contract (in (n u8)) (out u8) (require (le n 15)) (ensure true)))'
reject rename narrow 'Original proposal.  Cannot establish preservation.'
make_draft contract '(set low_bits (contract (in (x u8)) (out u8) (require true) (ensure true)))
                     (set low_bits (body (band x 15)))'
make_draft newparam '(set low_bits (contract (in (x u8)) (out u8) (require true) (ensure true)))
                     (set low_bits (body (band x 31)))'
reject newparam contract 'The same part was edited differently.'
# A bad head and a missing target cannot yield a draft.
make_draft bad '(set unused (body true))'
reject bad proposed 'Cannot compile'
"$a" canon "$src" | sed '/ (label odd) /d' > "$work/removed"
make_draft simple '(set odd (label last_bit))'
reject removed simple 'The target was removed'
# Count native compilations, including the no-op and a new caller.
# The shim runs the real compiler with exactly the bytes it was given.
(
    bin=${APACE_AUTHOR_BUILD:-apps/author/.build}
    mkdir "$work/probe"
    cp "$bin/compiler" "$work/compiler"
    cp "$bin/author" "$bin/scalar" "$work/probe/"
    cat > "$work/probe/compiler" <<'PROBE'
#!/bin/sh
set -eu
echo check >> "$probe/count"
exec "$probe/compiler"
PROBE
    chmod 700 "$work/probe/compiler"
    export APACE_AUTHOR_BUILD="$work/probe" probe="$work"
    count() {
        : > "$work/count"
        "$a" reconcile "$src" "$2" "$3" > "$work/out" 2> "$work/err"
        test "$(wc -l < "$work/count")" -eq "$1"
        has 'Original proposal.'
        has 'Combined draft.'
    }
    # Identical inputs can be reused after reading. Names alone never qualify.
    cp "$src" "$work/head"
    count 1 "$work/head" "$src"
    count 2 "$work/head" "$work/proposed"
    cmp "$work/proposed" "$work/out"
    cp "$work/more" "$work/head"
    count 4 "$work/head" "$work/proposed"
    has 'Combined draft.  5 established'
)
echo 'Scalar refactors covered new callers, semantic conflicts and all-or-nothing output.'
