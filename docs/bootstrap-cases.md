# Apace 0 · Bootstrap conformance cases

Use these cases to compare the [reader](bootstrap-profile.md), [emitter](bootstrap-emitter.md) and [executable layout](bootstrap-target.md) independently. The fixtures describe a target for the first translator. They do not contain the translator itself.

## Reversal image

Feed the 851 bytes of [reverse.apace](fixtures/reverse.apace) to the planner. Compare its complete result with the [saved plan](fixtures/reverse.plan) and feed that plan to the expander. This is the canonical form of the [two-byte program](compiler-examples.md#a-program-small-enough-for-the-seed). Decode each two-digit hexadecimal token in [reverse.hex](fixtures/reverse.hex) as one byte in order. Whitespace separates bytes. The expected executable is 1,741 bytes long. Compare the complete output, including the final instruction. No LF follows the binary image.

| File interval | Bytes | Contents |
|---|---|---|
| `[0, 232)` | 232 | ELF and program headers |
| `[232, 321)` | 89 | Common exit and eight failure entries |
| `[321, 796)` | 475 | `exchange` |
| `[796, 1592)` | 796 | `run` |
| `[1592, 1741)` | 149 | Entry adapter |

Check `e_entry = 0x00400638`. The writable load has zero file bytes and 60 memory bytes. The first segment ends at the end of the file. Decoding the code interval gives 277 instructions and 48 direct branch or call displacements. The 48 targets include repeated destinations.

| Function | Parameters | Result | Scratch range |
|---|---|---|---|
| `exchange` | `src` at 0 | Updated array at 4 | `[8, 24)` |
| `run` | `input` at 24, `used` at 28 | Status at 32, array at 36, count at 40 | `[44, 60)` |

The call at 918 ends at 923 and targets 321. The displacement is −602, giving `e8 a6 fd ff ff`. The adapter calls `run` at 1657 with `e8 9e fc ff ff`. A change to one of these fields can leave every instruction decodable yet still call the wrong code.

### Expanding the inner update

The first `put` in `exchange` writes a temporary at offset 8. The original array stays at 0. At file offset 345 the emitter evaluates the target index 0 and the source index 1. The following bytes end just before offset 446.

```text
345   c785 0c000000 00000000       index slot 12 = 0
355   c785 14000000 01000000       index slot 20 = 1
365   8b8d 14000000 81f9 02000000  load the source index and compare with 2
377   0f83 b8ffffff                on failure jump to 311
383   0fb6840d 00000000            load the selected original byte
391   8985 10000000                save it in slot 16
397   8b8d 0c000000 81f9 02000000  check the destination index
409   0f83 98ffffff                on failure jump to 311
415   8b85 00000000 8985 08000000  copy the original padded array
427   8b85 10000000 8b8d 0c000000  reload the byte and destination index
439   88840d 08000000              update the temporary
```

The next update reads the original byte zero and puts it into the result. On input `[17, 34]` the temporary is `[34, 34]` and the final result is `[34, 17]`.

## What the plan costs

The [plan](fixtures/reverse.plan) contains 817 ASCII bytes. The 20-byte header gives the capacities, storage and entry row. The remaining 73 rows select the 1,271 function bytes. The expander supplies the 470 fixed bytes, with variable fields derived from the header and row offsets. The input source and expected image have not changed.

| Rows, inclusive | Native offsets | Check |
|---|---|---|
| 0–1 | `[321,345)` | The requirement is true. Failure would target `E(68)`. |
| 2–7 | `[345,446)` | The six operations in the [inner update](#expanding-the-inner-update) load an original byte before writing a temporary. |
| 8–26 | `[446,796)` | Second update and guarantee, ending in return. Row 19 targets row 25 at 781. |
| 27–72 | `[796,1592)` | `run`. Row 35 calls row 0. Row 37 jumps to row 39 at 952. |

Change only the plan in each case. An expansion failure must deliver no executable prefix. A well-formed but incorrect plan needs a separate comparison.

| Mutation | Expected result |
|---|---|
| Remove the last LF, use a leading zero, add an operand or change `at8` to `at16` | Reject the encoding. |
| Change the header's entry row from 27 to 28 | Reject a non-entry row. |
| Set the target of row 35 to 27 or change row 37 to `jump 0` | Reject a self-call or a cross-function jump. |
| Change `ifz 44 71` at row 42 to target 73 | Reject a nonexistent row. |
| Set `W` to 56, or set `B` to 25 | Reject an out-of-frame slot or misaligned frame. |
| Lower the expander's image capacity to 1,740 | Reject before delivering an image. At 1,741 bytes require the full fixture. |
| Change row 2 to `set 12 1` | Structurally valid. The first changed byte is at file offset 351. The source-to-plan check and expected image both detect it. |
| Redirect row 37 to row 38 | Valid row address. The false arm overwrites the reversed array on two-byte inputs. Unequal bytes fail the guarantee before output. |

For the [digit function](#a-hand-encoding-experiment) placed first at frame offset zero, the same traversal yields 42 rows and 470 ASCII bytes, excluding any plan header, other functions and adapter. Its generated function occupies 675 bytes and the compact hand transcription occupies 47. Counting only the hand-written expander would hide the cost of producing and auditing these rows. This experiment supplies no size estimate for the whole planner.

## Reader failures

Run each mutation separately. Preserve canonical spacing except where the mutation tests spelling. Use the diagnostic categories from the [profile](bootstrap-profile.md#limits-and-diagnostics).

| Mutation | Expected finding |
|---|---|
| Change the header LF to CR LF | Category 1 at byte 9 |
| Remove the final LF | Category 1 at byte 850, the new end |
| Use `00` for a numeric atom, `256` for a byte or `(u32 4294967296)` | Category 1 at the offending numeral |
| Replace one digit in the target ID of `flip` to name a missing definition | Category 2 at the reference |
| Bind `used` again in the body | Category 2 at the second binding |
| Insert `(call flip input)` into an unselected contract arm | Category 2 even if the arm never runs |
| Replace a value with an equivalent `fold` or reference a later helper | Category 3 |
| Write a 129-byte local name | Category 4 with detail 7 under the proposed limits |
| Lower the image capacity to 1,740 and translate the original | Category 4 with detail 2. No partial image. |

## A hand-encoding experiment

One task shared by the planner and expander is deciding whether one more decimal digit fits in a word. The private function below receives the accumulated prefix and the **numeric** digit, after the reader has dealt with ASCII and leading zeros. It returns a flag and either the updated value or the original prefix. It can precede `run` in a bootstrap input.

```lisp
(fn @01ee130835a2487a99d57d454ff1a267
  (label append_digit)
  (export)
  (contract
    (in (prefix u32) (digit u32))
    (out (pair bool u32))
    (require true)
    (ensure
      (let fits
        (and (le digit (u32 9))
          (or (gt (u32 429496729) prefix)
            (and (eq prefix (u32 429496729)) (le digit (u32 5)))))
        (and (eq (first result) fits)
          (eq (second result)
            (if fits (add (mul prefix (u32 10)) digit) prefix))))))
  (body
    (let fits
      (and (le digit (u32 9))
        (or (gt (u32 429496729) prefix)
          (and (eq prefix (u32 429496729)) (le digit (u32 5)))))
      (pair fits (if fits (add (mul prefix (u32 10)) digit) prefix)))))
```

Here is a possible **hand transcription for the decimal reader in `S`** with its frame starting at offset zero. Offsets below are local to this function. The normal output of `T` follows the uniform emitter templates, including the predicate checks.

```text
 0   8b4500 8b4d04           load prefix and digit from 0 and 4
 6   83f909 771b             digit above 9 goes to 38
11   3d99999919 7714        prefix above 429496729 goes to 38
18   7205                    smaller prefix goes to 25
20   83f905 770d             at the limit, digit above 5 goes to 38
25   8d0480 8d0441           compute 5 × prefix, then twice that plus digit
31   ba01000000 eb02         flag = 1, continue at 40
38   31d2                    flag = 0, prefix still in EAX
40   895508 89450c c3        store flag and value at 8 and 12, return
```

The entry requirement is always true. The three rejection branches exactly negate `fits`. They leave the prefix unchanged. Success below the threshold reaches at most 4,294,967,289. At the threshold it reaches at most 4,294,967,295. The intermediate product by five also fits. These bounds justify the two address calculations as exact arithmetic and the stored pair satisfies the postcondition on both paths.

The compact function occupies 47 bytes. The baseline template expansion occupies 675 bytes, including checking the guarantee. To reproduce the comparison, take prefixes 0 through 1,023, 429,496,217 through 429,497,240, 2,147,483,648 and 4,294,967,295. Pair each with digits 0 through 15, 255 and 4,294,967,295. For each of the 36,900 pairs compute the mathematical result independently. Accept exactly when the digit is at most 9 and the result fits a word.

This is a useful unit of work for estimating the seed. The ratio cannot be extrapolated to the reader, type checker or linker. Compact hand encodings require separate review of every shortened branch and omitted check.

## Staged writes

Compile [staged.apace](fixtures/staged.apace) and compare the complete [47-row plan](fixtures/staged.plan). The [loop rule](bootstrap-emitter.md#staged-writes) applies to this single step.

```lisp
(next (put (put bytes 0 (at bytes 1)) (at bytes 0) (at bytes 0)))
```

Try all 512 admitted inputs. For each byte `x`, input `[0, x]` must return `[0, x]` because both writes target zero. Input `[1, x]` must return `[x, 1]`. Both the index and the value of the second write must see the original byte zero. Compare the output directly and repeat with the general copy rule.

The plan initializes state at offset 20 in row 9 and copies it to the result in row 27. Rows 16 and 21 check indices in slots 32 and 40. Rows 22 and 23 write the values from slots 36 and 44, in that order. No array copy occurs between the loop header and advance. The complete image is 1,290 bytes.

For fault tests, keep input `[1, 34]` and replace the update inside `next`. Observe the first exit and inspect the state at offset 20. Each fault must leave both bytes unchanged. The status numbers come from the [target](bootstrap-target.md).

| Replacement | First fault |
|---|---|
| `(put (put bytes 0 9) 2 10)` | 71 at the second index check |
| `(put (put bytes 2 9) 1 (add 255 1))` | 71 before the second value is evaluated |
| `(put (put bytes 0 9) 2 (add 255 1))` | 70 evaluating the second value before checking its index |
| `(put (put bytes 0 (add 255 1)) 0 9)` | 70 even though the second write would replace the first |

Repeat with a pair of arrays and a scalar. Include a `u32` chain, an unchanged component and a fault in the last component. Verify that no earlier component commits on failure. Swap two array paths of the same type or introduce an alias for one base and check that the entire step uses the copy rule. The [reversal plan](fixtures/reverse.plan) must remain byte-for-byte unchanged because `exchange` runs outside `next`.

## Template tests

- Check every pair of byte values for arithmetic and scalar comparisons. For words include zero, both sides of the sign bit, 65,535, 65,536 and the largest word. Multiplying 65,536 by itself must fault even though its low word is zero.
- Exercise both array widths at lengths 0, 1, 2, 3, 4 and 5. Preload scratch with nonzero bytes. Check padding, unchanged sources, the last valid index, the first invalid index and `4294967295`. A zero-length fill still evaluates a failing initializer.
- Call a two-argument function from its own second argument expression in a caller, as in `(call f 7 (call f 8 9))`. The outer call must still receive 7 first. Check a projected pair whose discarded component faults.
- Iterate zero, one and several times. Swap two scalar state components and update an array using an old scalar in the same step. Compare staged and copying implementations, including an index failure in the last component. Check `stop` with a faulting finish.
- Exercise one-byte reads and writes, oversized input, invalid counts, zero progress on write and failure after a partial write. A diagnostic result writes only to descriptor 2. The host discards any incomplete image.

## What has been checked

During design, two temporary expansions of the reversal program agreed byte for byte. One followed the expression tree and the other laid out the instructions for this particular program directly. They shared the instruction templates. An x86-64 emulator with modeled Linux calls executed the saved image on all 65,793 streams up to two bytes. Direct entry tests covered all 196,608 admitted array and length combinations, including nonzero unused storage.

Both digit implementations agreed with independent arithmetic on the 36,900 pairs above. Separate instruction tests covered all byte pairs for the six arithmetic and comparison operations, selected word boundaries, nested calls, loop transfers and staged updates.

Under x86-64 emulation, temporary implementations of staging and whole-state copying both matched the expected outputs for all 512 admitted inputs of [staged.apace](fixtures/staged.apace). The four fault cases returned the expected statuses with the old state intact. Additional cases checked mixed byte and word arrays, scalar replacements, unchanged leaves and the copy fallback.

During the architecture revision a temporary traversal of the source produced the saved 73 rows. A separate template expansion recovered all 1,741 expected bytes, including 48 direct displacements. The digit fragment reproduced the 675-byte baseline size. The model checked all 27 operation widths and rejected 19 invalid plans or limit violations. A temporary evaluation of the rows matched reversal on all 196,608 admitted array and length combinations. Redirecting row 37 caused exactly 65,280 guarantee failures. These are design checks against existing fixtures.

The [Apace planner](../bootstrap/planner.md#checks) and [expander](../bootstrap/readme.md#provisional-measurements) have since reproduced the complete reversal and staged-write plans and images from source under emulation. The staged update and a version using a local alias to force whole-state copying both passed all 512 inputs and the four fault cases. The [rotation fixture](../bootstrap/fixtures/rotate.apace) also preserved all three state components on a fault at the last word index.

The [development seed checks](../bootstrap/seed/0/readme.md#what-was-checked) repeated the rebuild using a Linux kernel and exercised the loader and stream adapter. Independent reconstruction from the hand encoding remains open.
