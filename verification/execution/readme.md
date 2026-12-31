# Native execution examples

After [building the native tools](../../readme.md), run `.build/verification-execution` from the repository root on Apple silicon or Linux x86-64. This exercises the [decimal reader and append example](../../docs/execution-examples.md), the [ID reader](../../docs/graph-examples.md#reading-apaces-own-ids) and the [original reversal function](../../docs/fixtures/reverse.apace).

## Try one input

From the repository root, build [the examples](examples.apace) and prefix each request with a one-byte operation.

```sh
set -eu
out=$(mktemp -d)
apps/author/apace-author build verification/execution/examples.apace "$out/example"
printf d255 | "$out/example" | od -An -tu1
printf i0123456789abcdef0123456789abcdef | "$out/example" | od -An -tu1
printf 'a\012\024\036\001c' | "$out/example" | od -An -tu1
```

The outputs in decimal are `255`, `1` and `10 99 30 2`.

| Operation | Input following the operation | Result |
|---|---|---|
| `d` | Zero to three bytes | A single parsed byte for a canonical decimal spelling, otherwise empty. `d0` returns a zero byte. |
| `i` | Exactly 32 bytes after removing the leading `@` | One byte, 1 for valid lowercase hexadecimal digits, 0 otherwise. |
| `a` | Three bytes of storage, one byte of used length and one byte to append | Updated storage followed by the new length. A full buffer gives an empty result. A length above three violates the helper precondition. |

## What the tests cover

[The driver](run.draft) gives the examples and reversal fixture private entries and adds [a batch entry](sweep.apace) in a temporary file. Compiler C checks each invocation's predicates. The tests also compare the results independently.

- **Decimal.** Enumerate every byte string through length three, including empty input. Emit the original buffer and value for every success. Compare this stream with all 256 spellings the test driver generates from the integers. Repeat lengths zero through two with unused bytes set to 57 and 255 instead of zero. Removing the final digit check must fault on `256` before returning. Allowing a leading zero must fail the postcondition on `01`.
- **IDs.** Substitute all 256 byte values at each of 32 positions surrounded by valid digits. Check all 512 pairs of prior validity and next byte with the native step and the [scalar checker](../scalar/readme.md). The driver checks membership in the literal alphabet. The [fold argument](../../docs/verification-examples.md#proving-a-fold) explains the additional reasoning required to cover combinations of substitutions.
- **Append.** Vary each original position independently over every byte, holding the others at the example values `10, 20, 30`. Try all 256 incoming bytes at each of the four legal lengths. Check the answer and read the original storage again after the call. The 786,432 checks include repeated buffers. The example represents the option payload as three byte fields and a length, so this helper has its own ID.
- **Reversal.** Invoke the pure function for all 65,536 two-byte buffers at each admitted length. Compare both output bytes, including unused storage, the length, status and both original bytes. These 196,608 calls exercise the pure entry inside one process. They do not test every host stream separately.

The decimal reader uses wide place-value arithmetic in its guarantee and checked byte arithmetic in its loop. The ID loop uses an explicit index and a separately checked step. These are compiler C implementations of the examples. General quantifiers, folds and memory regions remain outside this suite.
