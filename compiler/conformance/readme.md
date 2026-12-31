# Compiler conformance

Run the same two Apace programs and independent reference calculations on either target. After building [Compiler C](../c/readme.md#build-and-use-c2) and the [native tests](../../readme.md#running-the-tests), run the driver from the repository root.

```sh
.build/conformance "$work/c2"
```

The driver checks output bytes, exit status and empty stderr. It uses a private temporary directory and needs no installed Apace tools. A failure names the batch or the exact input to replay.

The [repository test runner](../../readme.md#running-the-tests) also includes [the decimal, ID, append and reversal checks](../../verification/execution/readme.md) in its `conformance` suite.

## Packets

Each batch covers all 65,536 ordered byte pairs. [The generator](run.draft) adds a 32-bit word and an alignment byte to each pair. It mixes deterministic samples with unsigned boundaries, including sums just below, at and above the largest word. Pass `16` after the compiler path to rotate every pair through all 16 selections, covering 1,048,576 packets.

[The program](packets.apace) reads little-endian words at all four alignments. For each packet it writes a saturating sum and two shifted words, with two padding bytes. One pad comes from a borrowed input after a private call, the other from the original loop state during a staged write. Computing their value exercises checked byte arithmetic and short-circuit division.

The native driver seeds each batch with its number. The `advance` helper computes the next sample as `16807 × seed mod 2147483647`. Splitting the seed at 127,773 keeps both products within a word because `2147483647 = 16807 × 127773 + 2836`. The reference computes shifts by multiplying or dividing by powers of two and uses word arithmetic for the padding bytes. On a mismatch it reports the batch, input pair and zero-based byte within the response.

## Write order

[The second program](order.apace) stages a four-byte write, a single-byte write and a scalar update. The driver checks all 40 placements in an eight-byte array, including overlapping writes. Values read the old array and later writes win.

Another 16 cases check [fault order](../../docs/bootstrap-emitter.md#staged-writes) and [exit status](../../docs/bootstrap-target.md#exit-routines). For example, `4810abcd` has a failing private precondition, an invalid destination and a division by zero. The call supplies the value for the write, so it must fail first with status 68. With `4800abcd`, the value succeeds and the index must fail with status 71.

These checks sample compiler behavior. They do not prove equivalence or qualify a compiler for release.
