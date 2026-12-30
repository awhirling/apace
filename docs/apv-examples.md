# APV · Replay cases

Design fixtures for the [release evidence model](apv.md). Start with [reverse.apace](fixtures/reverse.apace) and the [original APX image](fixtures/reverse.apx.hex). Request total exchange for the definition exporting `run` under `exchange_x86_64` version 0. Supply these expectations separately, before reading either evidence file.

## Three paths cover the exchange

Read the 851 source bytes and decode the APX hex to 1,345 binary bytes. Compare their identities and the entry ID with the header of [reverse.apv](fixtures/reverse.apv). The file has three attempts. Derive the required lengths from the matched entry signature even if the last attempt is missing.

| Input | Source and native result array | Count | Strings covered | Instructions | Workspace end | Return stack |
|---|---|---:|---:|---:|---:|---:|
| Empty | `[0, 0]` | 0 | 1 | 97 | 60 | 8 |
| `[a]` | `[a, 0]` | 1 | 256 | 97 | 60 | 8 |
| `[a, b]` | `[b, a]` | 2 | 65,536 | 179 | 60 | 16 |

Each status is zero. Count instructions from entry through the final return, including calls and private returns. Storage is in bytes. The exchange covers 65,793 strings. The source alone also admits arbitrary unused input bytes, giving 196,608 array and length pairs. Only the zero-filled tails reach this entry through the APX host.

Here is the last record with spacing added for reading.

```lisp
(evidence 0
  (for (length 2))
  (by
    (path 0
      (next 535 595 10 34 72 104 173 205 264 306 360 388 430 484
            612 641 703 743 793 821 863 917 945 987 1266 1280 host)
      (result 0 ((input 1) (input 0)) 2)
      (workspace 60)
      (stack 16))))
```

### Checking the two-byte case

Keep `a` and `b` arbitrary throughout. The source calls `exchange`, which writes `b` to index zero and `a` to index one. Both reads use the original array. The private guarantee holds by equality at each index. The caller returns status zero, that array and the original length, satisfying the selected arm of its guarantee.

Independently decode the APX text. Offsets below are relative to text. The [reversal layout](apx-examples.md#deriving-the-bytes) locates it in the file.

1. Start at 485. With `used = 2` the entry requirement holds and the two-byte arm runs. The conditional jumps at 529 and 589 fall through to 535 and 595. Both successors must appear in the record.
2. The call at 607 pushes 612 and enters at 10. The private frame now holds `[a, b]` and two padding bytes. The store at 128 makes the temporary `[b, b]`. The helper copies it to the result and stores the original `a` at index one at instruction 229. The guarantee compares `b` with `b` and `a` with `a`. Neither comparison assumes that `a` differs from `b`.
3. The return at 484 consumes the saved 612. The caller copies the result to workspace offset 36 and jumps from 624 to 641. The word store at 835 touches offsets 56 through 59. No access goes beyond the declared 60 bytes. The private call witnesses the need for 16 stack bytes.
4. Check the caller's status, count and array comparisons. The jump at 1027 reaches 1266. The guarantee check falls through to 1280. The final return consumes the original host address. Compare the complete result with the source and the record.

For lengths zero and one, the jump at 589 goes to 629 and skips the helper. The return stack holds just the host address. Those two cases share control flow but have different result expressions. Passing one cannot discharge the other.

## A counterexample in one byte

Change **file byte 689** from `0c` to `00` in a private copy. Select that copy as the expected candidate for this exercise. The original evidence no longer matches. [reverse-bad-branch.apv](fixtures/reverse-bad-branch.apv) names the changed image and supplies this attempt.

```lisp
(evidence 0
  (for (length 2))
  (counterexample (trap 0 (input 97 98) 69)))
```

The source returns `ba`. In the candidate the jump at text offset 624 now goes to 629. This overwrites `ba` with `ab`. The caller's guarantee fails and the branch at 1274 reaches text offset 4, the site for trap 69. The candidate returns no result. This one replay refutes the requirement that every two-byte call return normally.

Change the witness to `97 97`. The overwrite is unobservable for equal bytes and both executions return `aa`. Discard that attempt. If it is the only attempted proof or refutation, the two-byte case stays `unknown`.

## Results to distinguish

Run the following with no other evidence or search. When a test changes the subject, issue a new request for that candidate. Check a previous APV against the new request before attempting fresh reasoning.

| Change | Expected finding |
|---|---|
| Remove the last attempt | Lengths 0 and 1 hold. Report missing length 2 and `unknown` for total exchange. Supplying that record in a second matching file closes the gap. |
| Repeat length 1 in place of length 2 | Reject the duplicate within one file. Repeating a file also adds no coverage. |
| Replace successor 10 with 11, swap the two result terms or claim an eight-byte peak for length 2 | Discard the failed path. The record cannot direct the call, choose the answer or hide the nested return address. |
| Supply the counterexample for the unchanged image | Discard the mismatched subject. Replaying `ab` against the original returns `ba`. |
| Raise the declared input capacity to 3 at byte 36 | The layout still fits. Independently refute the binding to the source's two-byte type before deriving the cases. |
| Set workspace size to 44 or stack size to 8 | The header parses. The first store at 485 needs bytes 48–51. With the short stack, input `ab` reaches the extra push at 607. Each gives a concrete violation of its own bound. |
| Request all source array and length pairs | Even complete exchange evidence leaves 130,815 pairs with nonzero unused storage uncovered. |
| Accept only a newer rule set that excludes `path 0` | Stop using the affected derivations. Recheck by another accepted method or report the open cases. |
| Require compiler provenance as well | These files contain no build history. Retain the exchange result and leave the additional requirement open. |

## From a proof to a release

Suppose an installer requires total exchange, a return stack of at most 16 bytes and an authorized build. Given just the original source, image and complete APV, the intended report is as follows.

```text
established   total exchange     all 65,793 host inputs
established   return stack       16 bytes per invocation
unknown       build origin       missing authorized build record
unknown       release            depends on build origin
```

Now supply and validate the missing build and origin evidence. Reuse the two established answers if their subjects and assumptions still match. If a later policy requires an eight-byte stack, the two-byte case refutes that budget without changing the exchange result. If instead the machine has only eight bytes available today, keep the 16-byte release result and refuse activation here.

As a separate test, derive the two-byte case a second way by exact enumeration under the same model, covering the allowed initial states as well as the inputs. Withdraw `path 0` while retaining the enumeration rule. The two-byte case survives. Lengths zero and one need new support, so the whole exchange is open again. The concrete emulator runs below alone cannot supply the alternative proof.

## What has been checked

During design, temporary tools interpreted the source fragment and the native instruction forms used here with symbolic input bytes. They reproduced all three paths, result expressions, instruction counts and storage observations. Checks also covered swapped files, missing and duplicated coverage, altered path details, the signature mismatch, both short reservations and the two witnesses.

Separately, an x86-64 emulator matched the control transfers and storage extents on one representative per length. It ran all 65,793 strings against each image. The original returned the expected result every time. The changed image trapped on all 65,280 unequal pairs and returned normally on the remaining 513 strings.

The [worked release](release-examples.md) checks this evidence against a specific signed APX build before and after withdrawal of build authority. The general Apace checker and independent qualification of its machine model remain open.
