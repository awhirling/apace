# Apace 0 · Standard library cases

Design fixtures for the [standard library](standard-library.md). Each row supplies one package with exactly one source file. Use the [general source rules](graph.md#text-in-git) and a local inventory. No release has been published. The bootstrap translator and revision B do not accept this package format.

| Package | Inputs | Canonical object bytes |
|---|---|---:|
| `std_bounds` | [manifest](fixtures/stdlib/bounds/apace.pkg), [source](fixtures/stdlib/bounds/bounds.apace), [root lock](fixtures/stdlib/bounds/apace.lock) | 735 |
| `std_binary` | [manifest](fixtures/stdlib/binary/apace.pkg), [source](fixtures/stdlib/binary/binary.apace), [root lock](fixtures/stdlib/binary/apace.lock) | 1,760 |
| `std_sequence` | [manifest](fixtures/stdlib/sequence/apace.pkg), [source](fixtures/stdlib/sequence/sequence.apace), [root lock](fixtures/stdlib/sequence/apace.lock) | 1,198 |
| `field_reader` | [manifest](fixtures/stdlib/client/apace.pkg), [source](fixtures/stdlib/client/client.apace), [root lock](fixtures/stdlib/client/apace.lock) | 789 |

## Replaying a selection

For this exercise authorize these release records. Recompute each digest over the [canonical object](packages.md#what-identifies-the-bytes). Locks are separate inputs. Use only the lock of the selected root.

```lisp
(release 0 @8c8ee6a5b01942f69dda58b1f6462a21 (1 0 0)
  h6adaa3bfb29b2c5b09e912ad7fb8d82c0abc883cf6ea3174868b3aac3c6980dc)
(release 0 @d3f0e8c936484e008c508e88b14726ac (1 0 0)
  h8bf3f7fc760fe927fb5f873bf03a6d3c441816214a68ec1786b686b1aa25fae4)
(release 0 @d24ee00b62a44a2688538823b786d85d (1 0 0)
  h05e0bc848ace7fd2152627840183cc40c0747d7c8b6ce6227fe122c2b6f823b2)
```

Start at `field_reader`. Its body calls `read_u32_le` and its contract applies `u32_le_value`. Both are direct imports from `std_binary`. The binary package in turn imports `range_fits` for execution and `in_bounds` for checking. This gives the client two selected packages, one direct requirement and a 342-byte canonical lock. Its [portable bundle](packages.md#one-root-lock) occupies 3,626 bytes. The encoder belongs to the selected source snapshot even if the executable omits it. The search package is absent from both.

Try these changes independently.

| Change | Expected decision |
|---|---|
| Remove the value formula from the client's imports | Reject the reference in the guarantee even though the body resolves. |
| Refer directly to `range_fits` in the client | Require a direct dependency and import from `std_bounds`. The existing indirect pin alone is insufficient. |
| Drop the bounds pin, leaving the binary package's own lock intact | Missing indirect selection. |
| Change the formula for byte order locally and leave the pin intact | Integrity failure. A draft substitution needs explicit scope and a fresh check. |
| Remove the search package from the local inventory | The field reader remains reproducible. Checking the sequence package as its own root needs only its own inputs. |
| Offer a different package with the label `std_binary` | No change to any existing binding. |

## Can the read fit?

The public formula is `start + count ≤ size` over exact integers. All three arguments are unsigned. In the body, `start > size` immediately gives false. Otherwise `size − start` is representable, and comparing `count` with that difference gives precisely the formula. This check is useful even when a caller never decodes a word.

| Size | Start | Count | Fits |
|---:|---:|---:|---|
| 0 | 0 | 0 | Yes |
| 0 | 1 | 0 | No |
| 8 | 4 | 4 | Yes |
| 8 | 5 | 4 | No |
| 4,294,967,295 | 4,294,967,295 | 0 | Yes |
| 4,294,967,295 | 4,294,967,295 | 1 | No |

The last case distinguishes a negative answer from a fault in a naïve machine-width sum. Reversing the operands of `and` makes the second case fault at subtraction.

For a repeatable boundary test let `M = 4294967295`. Use all 2,744 triples drawn from `0, 1, 2, 3, 4, 5, 255, 256, 2147483647, 2147483648, M−4, M−3, M−1, M`. Compare each answer with an independent exact sum.

## Reading and writing the same four bytes

`u32_le_value(a, b, c, d)` means `a + 256b + 65536c + 16777216d`. Its largest value is 4,294,967,295. Evaluate the formula on four byte arguments. A caller with a short slice must guard the reads *before* applying it. The reader's guarantee first checks the range independently of the proposed answer. Even an erroneous `some 0` for an empty input must yield a false guarantee without an out-of-range observation.

| Input bytes in hex | Position | Answer |
|---|---:|---|
| Empty | 0 | `none` |
| `00 00 00` | 0 | `none` |
| `00 00 00 00` | 0 | `some 0` |
| `99 78 56 34 12` | 1 | `some 305419896` |
| `99 78 56 34 12` | 2 | `none` |
| `ff ff ff ff` | 0 | `some 4294967295` |
| `ff ff ff ff` | 4,294,967,295 | `none` |

After `k` iterations the reader's accumulator contains the first `k` bytes at their exact weights, with higher bits zero. The fit check justifies every `pos + i`. Shifts by 0, 8, 16 and 24 contribute disjoint bits. The encoder's prefix after `k` steps represents the low `8k` bits. The mask bounds each narrowing conversion by 255.

Require both laws. Reading the four-byte slice of an encoded word at zero returns that word. Encoding a successful read returns exactly the four selected bytes. Also check the [reference words](compiler-examples.md#writing-a-word) and each possible octet separately in each position. Reversing byte order in both bodies can pass both round trips and fail the independent vector `256 → 00 01 00 00`.

For 66,576 paired trials use the 14 boundary values above plus 305,419,896 and 4,294,967,264, the 1,024 single-octet trials with other bytes zero, and all 65,536 words with high half `v` and low half `65535 − v`. Include repeated inputs. Compare each encoded array with independently derived bytes before decoding.

### A real client

Decode the whitespace-separated hex in [reverse.apx.hex](fixtures/reverse.apx.hex) as 1,345 bytes. Do not execute it. Read a word at each position with four bytes remaining. Compare all 1,342 answers to an independent little-endian interpretation. At offsets 16, 20, 24, 28, 32, 36 and 40 expect `1281, 485, 60, 16, 24, 2, 2`.

The [client](fixtures/stdlib/client/client.apace) reads just the [input capacity field](apx.md#bytes-on-disk) at offset 36. Try every prefix length from 0 through 1,345. Lengths below 40 give `none`. Lengths of 40 or more give `some 2`. For a fixed buffer with 39 bytes used and spare zeroes, pass `(slice storage (u32 0) used)` on the completed array. Passing the entire backing array as a slice could invent a successful read. A successful field read says nothing about validity of the remaining header, the text or permission to run it.

Suppose a library update reverses both bodies **and** the public formula. The new reader, encoder and client may agree with one another. The original field bytes `02 00 00 00` now produce 33,554,432. Compare the two resolved formula meanings at publication and the client's old and new answers at adoption. Both exact checks fail even though the client's source and the definition IDs are unchanged.

Under [`source_0`](resources.md#source), count explicit element reads separately for each entry invoked as a root.

| Entry and case | Body reads | Check reads | Body iterations |
|---|---:|---:|---:|
| `read_u32_le`, missing | 0 | 0 | 0 |
| `read_u32_le`, present | 4 | 4 | 4 |
| `input_capacity_field`, present | 4 | 8 | 4 |
| `encode_u32_le` | 0 | 4 | 4 |

The client's guarantee reads the four bytes again. The body bound of four reads remains true. A budget of four combined reads fails. Neither counter measures how many bytes an actual calling convention copies.

## Finding a delimiter

Ask for the first occurrence of a delimiter in a byte slice, if present. The application supplies a runtime byte and a pure, total equality predicate. Here is the useful part of a [focus response](graph.md#what-an-agent-receives), using short names.

| Requested fact | Candidate |
|---|---|
| Input and result | `find_first` at `t = u8` and `c = u8` takes `(slice u8)` and `u8` and returns `(option u32)`. |
| Meaning | `is_first_match` requires a hit and excludes every earlier hit. Absence excludes every hit. |
| Binding | Supply a function and model of `(u8, u8) → bool`. Prove agreement on all byte pairs. No ordering laws. |
| Effects and storage | Pure. The loop carries one cursor and builds no collection. Check the bound predicate's own costs. |
| Change for a fresh client | Add one direct requirement and one pin. Import the function. Import the formula too if the client's own contract names it. |

Bind `same_byte` to a local function with `require true`, body `(eq a b)` and the corresponding guarantee. Bind `equal_bytes` to its specification with formula `(eq a b)`. This caller has inputs `line` and `delimiter`. The following guarantee and body use focus handles.

```lisp
(ensure
  (apply (with (of is_first_match u8 u8) equal_bytes)
    line delimiter result))
(body
  (use locate (with (of find_first u8 u8) (by same_byte equal_bytes)))
  (call locate line delimiter))
```

Expand `find_first` to `@80abff2db1d84549a91fc0a3d78dbc76` and `is_first_match` to `@5ce17c8c48784730928cc95603c0cd47`. Expand both local handles too. The model appears alone in the guarantee. The body binds the implementation and model together. The delimiter is ordinary data. Changing it from 58 to 10 needs no new specialization.

| Line | Delimiter | Result | Body predicate calls |
|---|---:|---|---:|
| `[]` | 58 | `none` | 0 |
| `[65, 58, 58, 66]` | 58 | `some 1` | 2 |
| `[58, 65, 66, 58]` | 58 | `some 0` | 1 |
| `[65, 58, 58, 66]` | 10 | `none` | 4 |

At loop entry the cursor counts the examined prefix and every earlier test was false. The presence of another element justifies incrementing even at maximum slice length. A hit at index `p` costs `p + 1` body calls. Absence costs exactly the length. Iterating over elements contributes no explicit `at` in the body. The formula separately checks the returned index before looking up a claimed hit. A proposed index of 4,294,967,295 on a short line must give false without fault.

For a finite independent exercise use all 512 boolean predicates on pairs from `{0, 1, 2}`, all 121 sequences over that alphabet of lengths zero through four and all three contexts. Look up the expected index in a simple forward scan. Check the answer and stopping point for all 185,856 cases. A table restricted to these values exercises the algorithm. A real byte binding still needs a total predicate and agreement over its entire domain.

### Two different failures

1. Replace the algorithm with one that returns the last hit. The duplicate delimiter in `[65, 58, 58, 66]` gives `some 2` and violates the formula.
2. Save the first hit and keep testing to the end. This preserves the answer for every total predicate. Issue a `source_0` budget on the closed `find_first` entry with the simple equality binding. On nonempty lines starting with the delimiter allow at most two `body entries`, the search itself and one predicate. The four-element line starting with 58 now costs five entries. Reject the budget claim while retaining the result proof.

A client that only needs a position can see exactly why collecting all [matching positions](behavior-examples.md#source) is unnecessary. The contract establishes which position, and the separate budget can protect early exit.
