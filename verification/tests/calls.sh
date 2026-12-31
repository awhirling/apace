#!/bin/sh
set -eu
umask 077
export LC_ALL=C
bin=${1:?supply the directory containing evaluate, check and oracle}
plans=verification/fixtures
src=$plans/diamond.apace
tmp=$(mktemp -d "${TMPDIR:-/tmp}/apace-calls.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM
root=@027378efb0544b6e8ab934f4ae56f098
leaf=@5437a6b4c7da4297a4812cd11e503825
probe=@691ad62c5d3443c9b9c36a6100fe62ae
commit=@8042fded96374985bd73544ddcd82be5

# Both paths lead to advance. Tightening its requirement fails inside probe.
{
    head -n 2 "$src"
    tail -n 1 "$plans/b.apace"
    tail -n 2 "$src"
} > "$tmp/tight"
sed '3s/(some (add sent count)))))$/(some (add count sent)))))/' "$src" > "$tmp/swapped"
sed '3s/(body .*/(body none))/' "$src" > "$tmp/broken"
# Drop the unique answers at both ends of the diamond. Reorder every slot.
sed '2,3s/(ensure .* (body /(ensure true)) (body /' "$src" > "$tmp/open"
awk 'NR == 1 { print; next } { a[NR]=$0 } END { for (i=NR; i>1; i--) print a[i] }' \
    "$tmp/open" > "$tmp/moved"
sed '3s/(add sent count)/(add count sent)/' "$tmp/open" > "$tmp/same"
sed '3s/(body .*/(body none))/' "$tmp/open" > "$tmp/different"

# Evaluate another call while preparing the third argument, then resume
# the outer call with a different target and the original first two arguments.
sed '2s/(if (eq (call test .*/(call write size sent (if (eq (call test size sent count) none) 0 count))))/
     5s/(call step size sent count)/(if (gt count (sub size sent)) none (call step size sent (sub (sub size sent) count)))/' \
    "$tmp/open" > "$tmp/nested"

# Distinct bindings can name the same definition. An unused second binding
# still participates in name resolution and cycle detection.
sed "2s/(use write $commit)/(use write $probe)/" "$src" > "$tmp/aliases"
sed "3s/(body /(body (use back $root) /" "$src" > "$tmp/cycle"
sed "5s/(call step /(use back $root) (call step /" "$src" > "$tmp/second-cycle"
sed "2s/(body /(body (use absent @00000000000000000000000000000001) /" "$src" > "$tmp/missing"
sed '2s/(use write /(use test /' "$src" > "$tmp/duplicate"
sed '2s/(use write /(use sent /' "$src" > "$tmp/shadow"
sed '2s/(call write /(call unknown /' "$src" > "$tmp/unbound"
sed '2s/(call write size sent count)/(call write size count)/' "$src" > "$tmp/arity"
sed '2s/(call write size sent count)/(call write size sent none)/' "$src" > "$tmp/type"
sed "4s/$leaf/$root/" "$plans/shared.apace" > "$tmp/public"

# Stress the per-call limit independently of the size of the source.
# The linear case doubles the last argument twice at each step. At zero
# the interval shrinks to one point, so further slope growth is meaningless.
chain() {
    awk -v depth="$1" -v fanout="$2" '
        NR == 1 {print}
        NR == 3 {
            call = "(call step size sent count)"
            for (i=1; i<=depth; i++) {
                line = $0
                sub(/\(le sent size\)/,"true",line)
                sub(/@[^ ]+/, sprintf("@%032d",i), line)
                sub(/advance/, "f" i, line)
                if (i==1) sub(/\(export\)/,"(export plan_write)",line)
                body = "none"
                if (i<depth) {
                    use = sprintf("(use step @%032d) ",i+1)
                    if (fanout)
                        body = use "(if (and (eq " call " none) (eq " call " none)) " call " none)"
                    else
                        body = use "(call step size sent (add (add count count) (add count count)))"
                }
                sub(/\(body .*/, "(body " body "))",line)
                print line
            }
        }' "$tmp/open"
}
chain 18 0 > "$tmp/linear"
chain 13 1 > "$tmp/wide"

evaluate() {
    { printf '%s\n' "$1"; cat "$tmp/$2"; } | "$bin/evaluate" > "$tmp/result"
    printf '%s\n' "$3" | diff -u - "$tmp/result"
}
evaluate '6 3 4' tight 'fault call_require 6 3 4 577 920'
evaluate '6 3 4' nested 'some 6'
evaluate '6 3 2' nested 'some 4'
evaluate '0 0 0' linear 'none'
evaluate '6 3 4' linear 'fault overflow 6 3 4 789 499'
evaluate '0 0 0' wide 'unknown work_limit 0 0 0 0 0'
"$bin/check" < "$tmp/wide" | grep -Fx 'unknown check_limit 0' > /dev/null
{ echo 1; cat "$tmp/tight"; } | "$bin/oracle" | grep -Fx 'matched 16777216' > /dev/null
for name in cycle second-cycle missing duplicate shadow; do
    "$bin/check" < "$tmp/$name" | grep -Fx 'invalid declaration 0' > /dev/null
done
for name in arity type unbound; do
    "$bin/check" < "$tmp/$name" | grep -Fx 'invalid expression 403' > /dev/null
done

session() {
    sh verification/session.sh "$bin" --graph "$@" > "$tmp/warm" 2> "$tmp/trace"
    diff -u - "$tmp/warm"
}
row() {
    if ! grep -E "^graph request=$1 id=$2 .*$3" "$tmp/trace" > /dev/null; then
        cat "$tmp/trace" >&2
        exit 1
    fi
}
replay() {
    cat "$2" "$3" | "$bin/check" > "$tmp/cold"
    sed -n "${1}p" "$tmp/warm" | diff -u "$tmp/cold" -
}

# A stable, unique leaf answer permits reuse through both paths. A failed
# leaf proof must still produce the public witness at the innermost call.
session "$src" "$tmp/swapped" "$tmp/broken" "$tmp/tight" "$tmp/aliases" "$tmp/public" <<'EOF'
established 8421376 25264128
established exact 8421376 25264128
refuted ensure 0 0 0 1827 2131 2829056
refuted call_require 0 0 1 1803 2146 5592320
established exact 8421376 25264128
established exact 8421376 33619968
EOF
row 1 "$root" "binds=$probe,$commit "
row 1 "$leaf" "callers=$probe,$commit "
row 2 "$probe" 'check=reuse '
row 2 "$commit" 'check=reuse '
row 2 "$root" 'check=reuse-helper-contract '
row 5 "$root" "binds=$probe "
row 5 "$commit" 'callers=- '
row 6 "$root" "callers=$probe "
replay 3 "$tmp/swapped" "$tmp/broken"
replay 4 "$tmp/swapped" "$tmp/tight"

# Now an answer can change without a contract change. Both intermediates
# must be rechecked and the public comparison must execute both graphs.
session "$tmp/open" "$tmp/moved" "$tmp/different" "$tmp/same" <<'EOF'
established 8421376 25264128
established exact 8421376 25264128
refuted result 0 0 0 1280 0 2829056
established exact 8421376 25264128
EOF
row 2 "$root" "binds=$commit,$probe callers=- reused=both check=reuse "
row 2 "$leaf" "callers=$commit,$probe reused=both check=reuse "
row 4 "$probe" 'reused=both check=check-helper-dependency '
row 4 "$commit" 'reused=both check=check-helper-dependency '
row 4 "$root" 'reused=both check=compare-answers '
replay 3 "$tmp/moved" "$tmp/different"

# Rename every input and local alias, reverse declaration order, reorder
# the root bindings and add a third, unused target. New expression types
# and incoming edges must be computed before reusing implementation checks.
sed -e "2s/(use test $probe) (use write $commit)/(use save $commit) (use unused $leaf) (use ask $probe)/" \
    -e '2s/call test/call ask/; 2s/call write/call save/; s/step/move/g' \
    -e 's/size/max_bytes/g; s/sent/cursor/g; s/count/length/g' "$tmp/open" |
    awk 'NR == 1 {print; next} {a[NR]=$0} END {for (i=NR; i>1; i--) print a[i]}' \
    > "$tmp/renamed"
session "$tmp/open" "$tmp/renamed" "$tmp/different" "$tmp/open" <<'EOF'
established 8421376 25264128
established exact 8421376 25264128
refuted result 0 0 0 1426 0 2829056
established exact 8421376 25264128
EOF
row 2 "$root" "binds=$commit,$probe,$leaf callers=- reused=none check=reuse "
row 2 "$leaf" "callers=$commit,$probe reused=none check=reuse "
row 2 "$commit" "binds=$leaf callers=$root reused=none check=reuse "
row 2 "$probe" "binds=$leaf callers=$root reused=none check=reuse "
row 4 "$root" "binds=$probe,$commit callers=- reused=none check=reuse "
replay 2 "$tmp/open" "$tmp/renamed"
replay 3 "$tmp/renamed" "$tmp/different"

# The same set of callees can behave differently when individual call
# sites swap targets. The other edits change just one literal or input.
sed '2s/(if (eq (call test .*/(if (eq (call test size sent count) (some 0)) (call write size sent count) none)))/
     3d
     4s/(body .*/(body (some 0)))/
     5s/(body .*/(body (some sent)))/' "$tmp/open" > "$tmp/choice"
sed '2s/use test/use write_once/; 2s/use write /use test /; 2s/use write_once/use write/' \
    "$tmp/choice" > "$tmp/exchange"
sed '2s/(some 0)/(some 1)/' "$tmp/choice" > "$tmp/one"
sed '4s/(some sent)/(some count)/' "$tmp/choice" > "$tmp/another"
session "$tmp/choice" "$tmp/exchange" "$tmp/one" "$tmp/another" <<'EOF'
established 8421376 16842752
refuted result 1 1 0 923 0 8355840
refuted result 0 0 0 923 0 8421376
refuted result 0 0 1 923 0 8388480
EOF
replay 2 "$tmp/choice" "$tmp/exchange"
replay 3 "$tmp/choice" "$tmp/one"
replay 4 "$tmp/choice" "$tmp/another"
printf 'Acyclic call checks passed.\n'
