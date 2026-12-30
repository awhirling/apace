# Rebuild Apace 0 on Linux x86-64

This is a provisional development build. Read the [trust record](readme.md) and compare the digest of `bootstrap/seed/0/sha256sums` with a copy you trust before using any commands from this directory. Run in an isolated environment with no network, secrets or writable source tree. Use a fresh shell at the repository root and an executable `/tmp`. The host supplies ordinary file utilities, `sha256sum` and `xxd`. No compiler, Python runtime or package downloads are needed.

Run the blocks in order in the **same shell**. Stop at the first failure. Keep the private directory for diagnosis on failure. Only the final block identifies usable development outputs.

## Check the inputs

The manifest covers the recipe, sources, fixtures, expected hashes, maps and two bootstrap inputs. Only a private copy of the expander gets execute permission.

```sh
set -eu
umask 077
seed="$PWD/bootstrap/seed/0"
sha256sum -c "$seed/sha256sums"
work=$(mktemp -d /tmp/apace.XXXXXXXX)
echo "$work"
mkdir "$work/first" "$work/rebuilt"
cp "$seed/expander.elf" "$work/first/expander.elf"
cmp "$seed/expander.elf" "$work/first/expander.elf"
chmod 700 "$work/first/expander.elf"
x="$work/first/expander.elf"
p="$work/first/planner.elf"
```

## Exercise the starting expander

Compare a complete executable. Replace row 70 with a branch beyond the final row. Rejection must return 1 with both streams empty.

```sh
xxd -r -p < docs/fixtures/reverse.hex > "$work/reference"
"$x" < docs/fixtures/reverse.plan > "$work/reverse"
cmp "$work/reference" "$work/reverse"
sed '72s/.*/ifnz 44 73/' docs/fixtures/reverse.plan > "$work/bad.plan"
status=0
"$x" < "$work/bad.plan" > "$work/rejected" 2> "$work/error" || status=$?
test "$status" -eq 1
test ! -s "$work/rejected"
test ! -s "$work/error"
```

## Recover the planner

The first line of `products.sha256` identifies the planner image. Check it before execution. Changing one digit of the helper ID must produce the nine-byte missing-definition diagnostic at source offset 746.

```sh
"$x" < "$seed/planner.plan" > "$p"
head -n 1 "$seed/products.sha256" > "$work/planner.sha256"
(cd "$work/first" && sha256sum -c "$work/planner.sha256")
chmod 700 "$p"
"$p" < docs/fixtures/reverse.apace > "$work/reverse.plan"
cmp docs/fixtures/reverse.plan "$work/reverse.plan"
sed 's/(use flip @1/(use flip @0/' docs/fixtures/reverse.apace > "$work/bad.apace"
printf '\002\352\002\000\000\000\000\000\000' > "$work/expected-error"
status=0
"$p" < "$work/bad.apace" > "$work/rejected" 2> "$work/error" || status=$?
test "$status" -eq 1
test ! -s "$work/rejected"
cmp "$work/expected-error" "$work/error"
```

## Rebuild both tools from source

Compare the planner's complete plan with the supplied one. Check the expander plan's digest before expanding it. Require identical executables before using either rebuilt tool.

```sh
"$p" < bootstrap/planner.apace > "$work/first/planner.plan"
cmp "$seed/planner.plan" "$work/first/planner.plan"
"$p" < bootstrap/expander.apace > "$work/first/expander.plan"
(cd "$work/first" && sha256sum -c "$seed/products.sha256")
"$x" < "$work/first/planner.plan" > "$work/rebuilt/planner.elf"
"$x" < "$work/first/expander.plan" > "$work/rebuilt/expander.elf"
cmp "$p" "$work/rebuilt/planner.elf"
cmp "$x" "$work/rebuilt/expander.elf"
p="$work/rebuilt/planner.elf"
x="$work/rebuilt/expander.elf"
chmod 700 "$p" "$x"
```

## Repeat with the rebuilt pair

Repeat the fixture and rejection checks. Generate the two plans in reverse order. Compare both plans, then expand them and compare both executables again. Use separate files so a failed command can never replace a working tool.

```sh
"$p" < docs/fixtures/reverse.apace > "$work/rebuilt/reverse.plan"
cmp docs/fixtures/reverse.plan "$work/rebuilt/reverse.plan"
"$x" < "$work/rebuilt/reverse.plan" > "$work/rebuilt/reverse"
cmp "$work/reference" "$work/rebuilt/reverse"
status=0
"$p" < "$work/bad.apace" > "$work/rejected" 2> "$work/error" || status=$?
test "$status" -eq 1
test ! -s "$work/rejected"
cmp "$work/expected-error" "$work/error"
status=0
"$x" < "$work/bad.plan" > "$work/rejected" 2> "$work/error" || status=$?
test "$status" -eq 1
test ! -s "$work/rejected"
test ! -s "$work/error"
"$p" < bootstrap/expander.apace > "$work/rebuilt/expander.plan"
"$p" < bootstrap/planner.apace > "$work/rebuilt/planner.plan"
cmp "$work/first/expander.plan" "$work/rebuilt/expander.plan"
cmp "$work/first/planner.plan" "$work/rebuilt/planner.plan"
"$x" < "$work/rebuilt/expander.plan" > "$work/again-x"
"$x" < "$work/rebuilt/planner.plan" > "$work/again-p"
cmp "$x" "$work/again-x"
cmp "$p" "$work/again-p"
```

## Run the generated programs

Check the saved staged-write image before running it. Exercise two distinct byte positions and a repeated index. The two executables printed at the end are the rebuilt development tools.

```sh
"$p" < docs/fixtures/staged.apace > "$work/staged.plan"
cmp docs/fixtures/staged.plan "$work/staged.plan"
"$x" < "$work/staged.plan" > "$work/staged"
xxd -r -p < bootstrap/fixtures/staged.hex > "$work/staged-reference"
cmp "$work/staged-reference" "$work/staged"
chmod 700 "$work/rebuilt/reverse" "$work/staged"
printf ab > "$work/input"
printf ba > "$work/expected"
"$work/rebuilt/reverse" < "$work/input" > "$work/output"
cmp "$work/expected" "$work/output"
printf '\001\042' > "$work/input"
printf '\042\001' > "$work/expected"
"$work/staged" < "$work/input" > "$work/output"
cmp "$work/expected" "$work/output"
printf '\000\042' > "$work/input"
"$work/staged" < "$work/input" > "$work/output"
cmp "$work/input" "$work/output"
printf 'Verified provisional tools\n%s\n%s\n' "$p" "$x"
```

For a later compile, save the planner's successful output in a new private file before invoking the expander. Check both exit statuses. A pipeline can hide a failed planner. Keep untrusted plans away from the expander and execute only reviewed outputs in isolation.
