# Apace compiler B

[b.apace](b.apace) reads one canonical `(apace 0)` stream and writes a Linux x86-64 executable directly. It is written in [revision 0](../docs/bootstrap-profile.md) and can compile itself. Only the first build needs the planner and expander.

This development compiler implements the [revision B profile](../docs/bootstrap-stages.md#the-first-compiler-revision). It inherits the [development seed's trust assumptions](../bootstrap/seed/0/readme.md). A repeatable self-build alone cannot qualify a compiler for release.

Use [compiler C](c/readme.md) for compiler development on Linux or Apple silicon. The earlier [Linux D2 experiment](linux/readme.md) demonstrates a single change to B. Both leave this bootstrap reproducible.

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

Read the [seed trust record](../bootstrap/seed/0/readme.md) first. Compare the [seed manifest](../bootstrap/seed/0/sha256sums), [startup adapter](../bootstrap/start.c) and [build program](build.draft) with copies you trust independently. Use a trusted checkout in an isolated Linux x86-64 environment without network access or secrets. Keep the sources read-only. Give the build a fresh, writable `.build` directory and a writable temporary directory that allows execution (`TMPDIR`, default `/tmp`).

From the repository root, [build the tools](../readme.md#build-the-tools) once. The startup adapter uses the seed to produce C2, then compiles the native Apace commands that perform the full rebuild below.

```sh
set -eu
mkdir -m 700 .build
cc -O2 -o .build/start bootstrap/start.c
.build/start
.build/setup
```

With the commands in place, rebuild B from the seed and check the result.

```sh
set -eu
work=$(.build/compiler)
b=$work/compiler
"$b/b2" < compiler/fixtures/words.apace > "$b/example"
cmp "$b/example" "$b/words"
```

The build prints progress on stderr and returns a fresh private directory on stdout only after every check passes. Keep `work` and `b` for the [Apple silicon build](macos/readme.md#rebuild-from-linux-b2) or pass `"$b/b2"` to the [C2 build](c/readme.md#build-and-use-c2). If a check fails, inspect the files in the directory named on stderr and discard its products. Nothing is installed.

### What the build checks

1. Verify the [compiler manifest](sha256sums) and every seed input before running anything from the seed. The manifest covers the seed manifest, compiler source, [host helpers](host_tools.draft), additional fixtures, shared CLI helpers and test programs. The build program pins its digest. Local checks cannot detect replacement of both the inputs and their verifier.
2. Repeat the [seed rebuild](../bootstrap/seed/0/rebuild.md), including the negative cases, full image comparisons and example runs. Only private copies get execute permission. The rebuilt planner and expander live under `$work/rebuilt`. The individual checksum results are in `$work/checksums`.
3. Check the 359,696-byte plan (16,501 rows), the 266,925-byte B0, its first [reordered reversal](fixtures/reordered.apace) image and B1 against fixed digests. B0 uses the original array calling convention. B1, B2 and a further self-build use the new convention and must match in all 267,587 bytes.
4. Compare B0, B1 and B2 on 14 sources, including the planner and expander. Check [15 exact diagnostics](tests/diagnostics.draft) on each compiler. Run the [executable fixtures](tests/fixtures.draft) and compare each status and both streams, including arithmetic faults and a late bounds fault.
5. Regenerate both revision 0 plans using the B2-built planner. Compare both before expansion, then require the B2-built expander to reproduce both original executables.

To rerun the shared checks from the same shell, use these commands.

```sh
.build/diagnostics "$b/b0" "$b/b1" "$b/b2"
.build/fixtures "$b"
```

## Verification scope

The original manual rebuild passed in an x86-64 Linux guest under QEMU and in an amd64 Linux container under OrbStack on Apple silicon. The native build also passed in the container with a read-only source tree and no network. All used the same [development seed](../bootstrap/seed/0/readme.md). Physical x86-64 hardware remains untested.

The diagnostic suite includes all eight [planner diagnostics](../bootstrap/planner.md#checks). An instruction emulator with modeled Linux calls exercised B2 output using temporary test tooling outside the rebuild.

- Both reversal images passed all 65,793 streams of length zero through two and refused a three-byte input with exit 64.
- Table lookup and staged record updates each passed all 65,536 two-byte inputs. At a fault on the second write, the two records and the option in the loop state still held their initial contents.
- The option loop passed all 256 one-byte inputs. After `some 1` followed by `none`, the helper's result slot contained zero in both the tag and the payload. A missing table entry also cleared the full three-field payload.
