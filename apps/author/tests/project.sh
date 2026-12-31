#!/bin/sh
set -eu
umask 077
export LC_ALL=C
cd "$(dirname "$0")/../../.."
a=apps/author/apace-author
w=$(mktemp -d "${TMPDIR:-/tmp}/author-project.XXXXXXXX")
trap 'rm -rf "$w"' EXIT
trap 'exit 1' HUP INT TERM
reject() {
    reason=$1
    shift
    if "$a" "$@" > "$w/rejected" 2> "$w/error" || [ -s "$w/rejected" ] ||
       ! grep -Fq "$reason" "$w/error"; then
        echo "Expected '$reason' from $*" >&2
        cat "$w/error" >&2
        exit 1
    fi
    test ! -e "$w/failure"
}

# The same file owns a function and the record immediately following it.
# Keep both IDs, original quotes, indentation, CRLFs and missing final LF.
src=$w/source
mkdir "$src"
printf '(apace 0)\r\n(fn @00000000000000000000000000000003\n  (label helper)  (export)\n  (contract (in (arg u8)) (out u8) (require true) (ensure true))\n  (body (at (bytes 4 "(\\")") 0)))\n(type @00000000000000000000000000000001 (label row) (shape (record (v u8))))' > "$src/a b.apace"
cat > "$src/main.apace" <<'EOF'
(apace 0)
(fn @00000000000000000000000000000002 (label main) (export run) (contract (in (src (array u8 1)) (used u32)) (out (pair u8 (pair (array u8 1) u32))) (require true) (ensure true)) (body (use local @00000000000000000000000000000003) (pair 0 (pair (put src 0 (call local 2)) used))))
EOF
printf '\t' > "$src/blank.apace"
echo ignore > "$src/note"
cp -R "$src" "$w/original"
"$a" check "$src"
"$a" focus "$src" helper main --shared > "$w/views"
s=$(awk 'NR==1 {print $2}' "$w/views")
"$a" list "$src" | grep -Fq "(index $s"
"$a" callers "$src" helper | grep -Fq '(direct main '
echo "(change $s (set helper (label renamed)) (set main (label renamed)))" |
    "$a" change "$src" --out "$w/renamed"
sed 's/(label helper)/(label renamed)/' "$src/a b.apace" > "$w/expected"
# Some sed implementations add LF. Compare the original spelling directly.
tr -d '\n' < "$w/expected" > "$w/flat"
tr -d '\n' < "$w/renamed/a b.apace" | cmp - "$w/flat"
cmp "$src/blank.apace" "$w/renamed/blank.apace"
test ! -e "$w/renamed/note"
reject 'Ambiguous label' focus "$w/renamed" renamed
"$a" focus "$w/renamed" @00000000000000000000000000000003 --body > "$w/explicit"
rev=$(awk 'NR==1 {print $2}' "$w/explicit")
echo 'arg' | "$a" replace "$w/renamed" @00000000000000000000000000000003 0 "$rev" --out "$w/edited"
cmp "$w/renamed/main.apace" "$w/edited/main.apace"
grep -Fq '(body arg)' "$w/edited/a b.apace"
grep -Fq '(type @00000000000000000000000000000001' "$w/edited/a b.apace"
"$a" check "$w/edited"
echo "(change $s (set main (label main)))" | "$a" change "$src" --out "$w/same"
for name in 'a b' main blank; do cmp "$src/$name.apace" "$w/same/$name.apace"; done

# Add and reference a definition in the same proposal. ID generation and
# call resolution are the ordinary author's job, never a filename heuristic.
cat > "$w/edits" <<EOF
(change $s
 (set helper (body (call fresh arg)))
 (add (fn fresh (export) (contract (in (b u8)) (out u8) (require true) (ensure true)) (body b))))
EOF
reject 'Choose --into' change "$src" --out "$w/failure" < "$w/edits"
reject 'Usage' change "$src" --out "$w/failure" --into ../lost.apace < "$w/edits"
"$a" change "$src" --out "$w/add" --into fresh.apace < "$w/edits"
grep -Fq '(label fresh)' "$w/add/fresh.apace"
"$a" check "$w/add"
"$a" change "$src" --out "$w/extend" --into 'a b.apace' < "$w/edits"
grep -Fq '(label fresh)' "$w/extend/a b.apace"
"$a" check "$w/extend"
cmp "$src/main.apace" "$w/extend/main.apace"
reject 'new output directory' change "$src" --out "$w/add" < "$w/edits"
echo "(change $s (set helper (body true)))" | reject 'types' change "$src" --out "$w/failure"
grep -Fq 'a b.apace:5:' "$w/error"
diff -r "$src" "$w/original"
mv "$src/a b.apace" "$src/h.apace"
reject 'Stale snapshot' change "$src" --out "$w/failure" --into new.apace < "$w/edits"

# Read-only context can satisfy bindings but is never copied into the draft.
mv "$src/h.apace" "$w/library"
"$a" focus "$src" --context "$w/library" main --body > "$w/library-view"
rev=$(awk 'NR==1 {print $2}' "$w/library-view")
echo "(change $rev (set helper (label hacked)))" |
    reject 'read-only context' change "$src" --context "$w/library" --out "$w/failure"
echo "(change $rev (set main (label changed)))" |
    "$a" change "$src" --context "$w/library" --out "$w/client"
"$a" check "$w/client" --context "$w/library"
cmp "$w/library" "$w/original/a b.apace"
printf '\n' >> "$w/library"
echo "(change $rev (set main (label changed)))" |
    reject 'Stale snapshot' change "$src" --context "$w/library" --out "$w/failure"
ln -s "$w/library" "$src/link.apace"
reject 'regular' list "$src"
rm "$src/link.apace"
printf '(apace 0)\036' > "$src/bad.apace"
reject 'separator' list "$src"
printf '(apace 0)\n(fn ' > "$src/bad.apace"
reject 'bad.apace:2:5: Unmatched parenthesis.' list "$src"
echo 'Project snapshots, part placement, additions and checked drafts passed.'
