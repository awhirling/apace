# Apace compiler B

[b.apace](b.apace) reads one canonical `(apace 0)` stream and writes a Linux x86-64 executable directly. It is written in [revision 0](../docs/bootstrap-profile.md) and can compile itself. Only the first build needs the planner and expander.

This development compiler implements the [revision B profile](../docs/bootstrap-stages.md#the-first-compiler-revision). It inherits the [development seed's trust assumptions](../bootstrap/seed/0/readme.md). A repeatable self-build alone cannot qualify a compiler for release.

## Compiling a program

After the [rebuild](#rebuild-from-source), use `"$b/b2" < compiler/fixtures/words.apace > "$b/example"` in the same shell. On success, stdout contains the whole ELF image. The compiler accepts up to 1,048,576 source bytes and emits at most 16,777,216 bytes. It uses the [bounded stream adapter](../docs/bootstrap-target.md#entry-adapter) with the original `run` signature and no flags.

A rejected source returns 1 with empty stdout and a [nine-byte diagnostic](../docs/bootstrap-profile.md#limits-and-diagnostics) on stderr. Discard partial output on a host error. Keep outputs private and check the exit status before using them.

## What's implemented

- Definitions stay in ID order. A `use` can point in either direction. Every declared edge counts for cycle detection, including edges in unused functions. [Reordered reversal](fixtures/reordered.apace) puts the caller first. [Cycle](fixtures/cycle.apace) fails with category 2 at byte 537, the ID that closes the cycle.
- `(len a)` evaluates the array and returns its length as `u32`. A private helper receives a direct array parameter by read-only address. Pairs and return values still travel by value. [Borrow](fixtures/borrow.apace) calls the same helper twice in one expression, updates a computed array and checks the original input in the caller's guarantee.
- `(u8 n)` spells a byte explicitly. `(convert u8 x)` and `(convert u32 x)` preserve the value or fault. `div`, `rem`, `band`, `bor` and `bxor` take two like unsigned words. `bnot` complements one word. `shl` and `shr` check the entire unsigned count against the left operand's width before shifting. Shifted-out bits are discarded. [Words](fixtures/words.apace) writes the [five example words](../docs/compiler-examples.md#writing-a-word) in little-endian order.
- [Faults](fixtures/faults.apace) emits byte `81` in hex for input byte zero. Inputs 1 through 6 select a shift by 8, a shift by 32, a wide count of 256 on a byte, narrowing 256, division by zero and remainder by zero. Each exits with status 70 and empty streams. The local named `shl` exercises compatibility with older source.

### Records and options

[Table lookup](fixtures/table.apace) defines a record with a presence flag, byte and offset. The caller constructs two entries and passes the table to a helper declared later. The helper returns `(option @…)`. An empty slot and an out-of-range key both produce `none`. The caller reads the entry only in the `some` arm. The helper checks its guarantee with the arms in the opposite order.

- A record has one or more `bool`, `u8` or `u32` fields. Supply them exactly once in declaration order with `make`. A `field` selection evaluates the whole record. [Nominal identity](fixtures/nominal.apace) deliberately fails at byte 228 because two distinct IDs describe equally shaped records.
- A fixed array may contain a record. Each field occupies one four-byte slot. Array length times record stride must fit the writable storage limit. `fill` evaluates its initializer once even when the length is zero.
- An option carries one scalar or record. `none` takes its type from context. Write `(as (option u8) none)` for an independent initializer. `as` checks an exact type and performs no conversion. A `match` needs one `(none …)` arm and one `((some x) …)` arm. Only the second pattern introduces a name, local to its own arm. Both arms are checked. Only the selected arm executes.
- [Loop steps](fixtures/options.apace) can match and either advance or stop. In [staged updates](fixtures/records.apace), each pending write retains the index and **all** the fields of its new element. A later bounds failure leaves the original state intact. Repeated indices commit in source order.

Keep wide literals explicit. Equality remains scalar. General variants, nested record fields, slices, arbitrary option payloads and implicit numeric widening are outside B.

### Reading the compiler

The large tables stay inside `compile`. Search for these loop bindings in the final definition.

| Pass | Work |
|---|---|
| `scan`, `grammar`, `names` | Index the complete input before resolving names. Keep source offsets and link each `use` to a definition. |
| `graph` | Traverse every root with an explicit caller and next edge per definition. An edge into an active definition closes a cycle. |
| `infer` | Register nominal types, collect signatures, then check predicates and bodies. Resolve pair and option constraints with an explicit work stack. Finish independent initializers and match subjects before using their bindings. |
| `measure` | Compute storage in words after resolving option payloads. Reject ambiguous `none` and excessive sizes before assigning slots. |
| `staging`, `slots` | Apply the [staged-write rule](../docs/bootstrap-emitter.md#staged-writes). Mark indirect parameters and aliases. Keep argument storage live until the callee's guarantee finishes. |
| `lower` | Evaluate arguments before installing any callee parameters. Record instructions, destination labels and byte offsets. Check the image and writable storage limits. |
| `walk` | Resolve displacements and write the headers, instruction bytes and stream adapter into the private output array. |

Internal operations 1–27 follow the [original templates](../bootstrap/readme.md#reading-the-source). Operations 28–31 take an address, copy through an address or load an indexed byte or word. Operations 32–43 implement checked narrowing, division, remainder, bitwise operations and shifts. Operation 44 clears an entire absent option. Operations 45–48 fill record arrays, read direct and borrowed elements, and write a complete element after the index check. These numbers stay inside B. The frozen plan format is unchanged.

### Measuring array calls

[Reads](fixtures/reads.apace) makes 1,024 calls on the same 1 MiB input. A memory trace of the B2 output with input `abc` recorded 1,024 four-byte writes to the parameter at writable offset 1,048,616 and 2,048 bytes read from the array, one byte each for the body and guarantee per call. No array bytes were copied for argument passing or initial materialization. The adapter reads into the input slot directly. The index and scalar result transfers each account for another 4,096 bytes. To repeat the measurement, trace the generated program's memory accesses to the input range and parameter slot separately from adapter I/O. The output byte alone only checks the answer.

## Rebuild from source

Run the [seed rebuild](../bootstrap/seed/0/rebuild.md) first in an isolated Linux x86-64 environment. Continue at the repository root in the **same shell** with the rebuilt `p`, `x` and private `work` directory. Stop on any failure. [sha256sums](sha256sums) covers this version of the source and its fixtures. The checks below use the fixed target and capacities above.

The seed pair generates a 359,696-byte plan with 16,501 rows and expands it into the 266,925-byte B0. B0 uses the original array calling convention. B0 compiles the same source into B1 with the new convention. B1, B2 and the next self-build must match in all 267,587 bytes.

```sh
set -eu
sha256sum -c compiler/sha256sums
b="$work/compiler"
mkdir "$b"
"$p" < compiler/b.apace > "$b/b.plan"
printf '%s  %s\n' 6f37cbee8b7005ccca76e64d0b0f01430e81fc4e90170aa3eee22661ec7369f5 "$b/b.plan" | sha256sum -c -
"$x" < "$b/b.plan" > "$b/b0"
printf '%s  %s\n' d412db4eced0b8afbf3a83659e1da774354c925132794e1a1ad35f6e78cd111c "$b/b0" | sha256sum -c -
chmod 700 "$b/b0"
"$b/b0" < compiler/fixtures/reordered.apace > "$b/forward0"
printf '%s  %s\n' 990ca190cd039426675e7659fe0c720d23ad189919f73958313483f5dc37f11b "$b/forward0" | sha256sum -c -
"$b/b0" < compiler/b.apace > "$b/b1"
printf '%s  %s\n' bb7180d6dc02129755a7c3c33efa33866e2980cc4febbe9d73f5ed85484bd874 "$b/b1" | sha256sum -c -
chmod 700 "$b/b1"
"$b/b1" < compiler/fixtures/reordered.apace > "$b/forward1"
cmp "$b/forward0" "$b/forward1"
"$b/b1" < compiler/b.apace > "$b/b2"
cmp "$b/b1" "$b/b2"
chmod 700 "$b/b2"
"$b/b2" < compiler/fixtures/reordered.apace > "$b/forward2"
cmp "$b/forward1" "$b/forward2"
"$b/b2" < compiler/b.apace > "$b/again"
cmp "$b/b2" "$b/again"
```

Compare the three compilers on the same inputs. Check the exact diagnostics for a cycle, conflicting record identities, field order, missing and duplicate arms, ambiguous absence and an oversized table. Run the examples and check the late bounds fault.

```sh
for src in docs/fixtures/reverse docs/fixtures/staged bootstrap/fixtures/bump \
    bootstrap/fixtures/rotate compiler/fixtures/words compiler/fixtures/reads \
    compiler/fixtures/borrow compiler/fixtures/faults compiler/fixtures/options \
    compiler/fixtures/table compiler/fixtures/records bootstrap/planner bootstrap/expander
do
    name=$(basename "$src")
    "$b/b0" < "$src.apace" > "$b/from0"
    "$b/b1" < "$src.apace" > "$b/from1"
    "$b/b2" < "$src.apace" > "$b/$name"
    cmp "$b/from0" "$b/$name"
    cmp "$b/from1" "$b/$name"
done

cp compiler/fixtures/cycle.apace "$b/cycle"
cp compiler/fixtures/nominal.apace "$b/nominal"
sed 's/(present false) (value 0)/(value 0) (present false)/' compiler/fixtures/table.apace > "$b/order"
sed 's/ (none (stop sum_bytes))//' compiler/fixtures/options.apace > "$b/incomplete"
sed 's/((some n) (next (add sum_bytes n)))/(none (next sum_bytes))/' compiler/fixtures/options.apace > "$b/duplicate"
sed 's/(if (gt end cursor) (some 1) none)/(let x none (some 1))/' compiler/fixtures/options.apace > "$b/unknown"
sed 's/ 2 (make/ 4294967295 (make/' compiler/fixtures/records.apace > "$b/large"
while read name error
do
    printf '%s\n' "$error" | xxd -r -p > "$b/expected"
    for c in "$b/b0" "$b/b1" "$b/b2"
    do
        status=0
        "$c" < "$b/$name" > "$b/output" 2> "$b/error" || status=$?
        test "$status" -eq 1
        test ! -s "$b/output"
        cmp "$b/expected" "$b/error"
    done
done <<'CASES'
cycle      021902000000000000
nominal    02e400000000000000
order      02be01000000000000
incomplete 018201000000000000
duplicate  02bd01000000000000
unknown    02e702000000000000
large      040401000008000000
CASES

chmod 700 "$b/table" "$b/records" "$b/options"
printf '\000\101' | "$b/table" > "$b/output"
printf '\001\101' | "$b/table" >> "$b/output"
printf '\377\101' | "$b/table" >> "$b/output"
printf '\000\101\000' > "$b/expected"
cmp "$b/expected" "$b/output"
printf '\000\101' | "$b/records" > "$b/output"
printf '\001\101' | "$b/records" >> "$b/output"
printf '\021\101' > "$b/expected"
cmp "$b/expected" "$b/output"
for n in 0 1 2 3
do
    printf "\\00$n" | "$b/options" > "$b/option$n"
done
cat "$b/option0" "$b/option1" "$b/option2" "$b/option3" > "$b/output"
printf '\000\001\002\377' > "$b/expected"
cmp "$b/expected" "$b/output"
status=0
printf '\002\101' | "$b/records" > "$b/output" 2> "$b/error" || status=$?
test "$status" -eq 71
test ! -s "$b/output"
test ! -s "$b/error"

chmod 700 "$b/reverse" "$b/forward2" "$b/words" "$b/reads" "$b/borrow" "$b/faults"
printf ab > "$b/input"
printf ba > "$b/expected"
for image in "$b/reverse" "$b/forward2"
do
    "$image" < "$b/input" > "$b/output"
    cmp "$b/expected" "$b/output"
done
"$b/words" < /dev/null > "$b/output"
printf '00000000ff0000000001000078563412ffffffff\n' | xxd -r -p > "$b/expected"
cmp "$b/expected" "$b/output"
printf abc | "$b/reads" > "$b/output"
printf '\140' > "$b/expected"
cmp "$b/expected" "$b/output"
printf abcd | "$b/borrow" > "$b/output"
printf '\236bcd' > "$b/expected"
cmp "$b/expected" "$b/output"
printf '\000' | "$b/faults" > "$b/output"
printf '\201' > "$b/expected"
cmp "$b/expected" "$b/output"
for n in 1 2 3 4 5 6
do
    status=0
    printf "\\00$n" | "$b/faults" > "$b/output" 2> "$b/error" || status=$?
    test "$status" -eq 70
    test ! -s "$b/output"
    test ! -s "$b/error"
done
```

Finally, use the planner and expander compiled by B2 to regenerate both revision 0 plans and both original executables. Compare each plan before expanding it.

```sh
chmod 700 "$b/planner" "$b/expander"
"$b/planner" < bootstrap/planner.apace > "$b/h"
cmp "$b/h" "$work/rebuilt/planner.plan"
"$b/planner" < bootstrap/expander.apace > "$b/g"
cmp "$b/g" "$work/rebuilt/expander.plan"
"$b/expander" < "$b/h" > "$b/p"
"$b/expander" < "$b/g" > "$b/x"
cmp "$b/p" "$p"
cmp "$b/x" "$x"
printf 'Verified development compiler at %s\n' "$b/b2"
```

## Verification scope

The commands above passed in an x86-64 Linux guest under QEMU and in an amd64 Linux container under OrbStack on Apple silicon. Both used the same [development seed](../bootstrap/seed/0/readme.md). Physical x86-64 hardware remains untested.

Separate checks reproduced all eight [planner diagnostics](../bootstrap/planner.md#checks) with B0, B1 and B2. An instruction emulator with modeled Linux calls exercised B2 output using temporary test tooling outside the rebuild.

- Both reversal images passed all 65,793 streams of length zero through two and refused a three-byte input with exit 64.
- Table lookup and staged record updates each passed all 65,536 two-byte inputs. At a fault on the second write, the two records and the option in the loop state still held their initial contents.
- The option loop passed all 256 one-byte inputs. After `some 1` followed by `none`, the helper's result slot contained zero in both the tag and the payload. A missing table entry also cleared the full three-field payload.
