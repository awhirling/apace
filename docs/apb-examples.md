# APB · Rebuilding the reversal program

Design fixtures for [APB 0](apb.md). Compare [reverse.apb](fixtures/reverse.apb) with [reverse.elf.apb](fixtures/reverse.elf.apb). Both builds start with exactly the same [source](fixtures/reverse.apace), select the definition exporting `run` and use the same planner. They first differ in the emission choice.

| Observation | APX | Linux ELF |
|---|---:|---:|
| Recipe bytes including LF | 283 | 349 |
| Complete APB bytes | 1,062 | 1,232 |
| Plan bytes | 817 | 817 |
| Image bytes | 1,345 | 1,741 |
| File offset of `run` | 549 | 796 |
| Source checks retained | 20 | 20 |
| Embedded adapter checks | 0 | 4 |

The APX record describes a reconstruction by the published emission rules. The Linux record pins both producing tools by their exact executable bytes. Neither file establishes the historical origin of a distributed copy.

## Repeat the builds

1. Start with an independently selected [development seed](../bootstrap/seed/0/readme.md). Under the [rebuild procedure](../bootstrap/seed/0/rebuild.md#recover-the-planner), the 92,768-byte expander reads the 146,413-byte planner plan and produces the 125,310-byte planner. Match its bytes against the expected planner identity. The expander is also the Linux emission tool.
2. Give the planner the 851 source bytes. Compare its output to the [saved plan](fixtures/reverse.plan) in full, including the last LF. The header is `plan 0 2 2 60 24 27`. This gives capacities of two, 60 workspace bytes and the `run` frame at offset 24. Its first row is 27. The call to `exchange` gives a depth of two, hence 16 return stack bytes.
3. For APX, apply the [reference expansion](apx-examples.md#deriving-the-bytes) to the regenerated rows and selected entry ID. Compare with [reverse.apx.hex](fixtures/reverse.apx.hex). For Linux, feed the regenerated plan to the expander and compare with [reverse.hex](fixtures/reverse.hex). Decode both hex files to binary first.
4. Regenerate the report from the original source, row layout and emitted bytes. Serialize each complete record with [canonical spacing](apb.md#apb-0-on-disk). Compare the recipe line separately, then every byte of the APB. Repeat from empty caches.

For the APX example the source, entry ID, image and exchange model must also match [reverse.apv](fixtures/reverse.apv). That file is unnecessary for emission. Adding it afterward lets the checker address the [exchange claim](apv.md#deriving-the-cases). A policy requiring the original APX emitter image still lacks that input.

## Follow one check

The last source check in each record is the guarantee of `run`.

```text
(retain 71 456 69 1338)
(retain 71 456 69 1585)
```

Read these as alternatives from the two files. Source byte 456 opens `(ensure …)`. Plan row 71 is `guard 44 69`. It tests the boolean at workspace offset 44 and branches on false. Both images must enforce that test.

| Image | Branch file offset | Instruction bytes | Target file offset |
|---|---:|---|---:|
| APX | 1,338 | `0f 84 04 fb ff ff` | `1344 − 1276 = 68` |
| ELF | 1,585 | `0f 84 ec fa ff ff` | `1591 − 1300 = 291` |

APX file offset 68 is text offset 4, the trap for code 69. Linux offset 291 is the entry for exit 69. The locations differ because the same function rows start at file offsets 74 and 321.

Independently count the two requirements, two guarantees, fourteen array reads and two array updates. The nested update at source byte 229 is checked at row 5 before the outer update at byte 224 is checked at row 11. Sorting the report by source position would reverse their evaluation order.

The Linux adapter begins at file offset 1,592. Its four checks are at 1,617, 1,633, 1,674 and 1,719. A host invoking APX has its own [boundary duties](apx.md#calling-the-entry). The absence of adapter checks in its image cannot discharge them.

### One site with two branches

Try the [staged update](fixtures/staged.apace) through the Linux route. Its [plan](fixtures/staged.plan) has 13 source checks and the [image](../bootstrap/fixtures/staged.hex) has 14 branches enforcing them. These three records show both delayed stores and a check with two failure branches.

```text
(retain 16 502 71 589)
(retain 21 497 71 691)
(retain 40 402 70 1003 1014)
```

Rows 16 and 21 check the destinations of the writes that commit at rows 22 and 23. Row 40 implements `(sub 1 slot)`. Its first branch checks for a borrow and its second checks the byte range. Both lead to exit 70. Dropping the second branch from the record leaves the site count unchanged but loses an instruction the checker must reconcile.

## Locate the first disagreement

### Different recipe, identical image

Rename the label `reverse_input` to `reverse_bytes`. Keep its ID and export unchanged. The two names have equal length, so all later source offsets stay fixed. Replan and rebuild. The source identity and recipe change, while the plan, image and every result line stay identical for each target.

The old APV names the old source. It cannot be silently attached to the renamed snapshot. A checker can reestablish the binding and reuse facts independent of the changed label under the [reuse rules](apv.md#reuse-and-withdrawal).

### Different source, different image

In a private draft, change only the returned status from zero to one. Leave the guarantee requiring zero intact. The first differences are as follows.

| Stage | Byte | Before | After |
|---|---:|---|---|
| Source | 787 | `(pair 0 …)` | `(pair 1 …)` |
| Plan | 353 | Row 30, `set 32 0` | Row 30, `set 32 1` |
| APX | 605 | `00` | `01` |

The original recipe no longer describes this build. The new image reproduces the edit exactly, but `run` now fails its guarantee before returning. Publication requires a separate [source decision](verification.md#scope-of-a-decision).

### Same recipe, different image

Change only APX file byte 689 from `0c` to `00`. The original record detects an image mismatch. Now let the supplier also replace the image digest in the APB. Keep the independently requested recipe fixed.

The modified image matches the supplier's new digest. Even the check locations still agree. The changed jump selects which value gets checked. A fresh expansion of row 37 goes to row 39, while the changed jump goes to row 38. The first differing image byte is 689. The [APV counterexample](apv-examples.md#a-counterexample-in-one-byte) separately shows the consequence on `ab`.

## Other reader cases

| Change | Expected finding |
|---|---|
| Drop the last LF, add an unknown field or spell a length with a leading zero | Reject the encoding. |
| Supply the hex text as the image | Reject the length before comparing bytes. |
| Lose the planner but keep the plan | Report the missing planner. A comparison starting at the plan covers emission only. |
| Substitute another planner of the same size | Reject the tool identity before invoking it. |
| Remove a check, duplicate a row or map the first read to its enclosing update | Reject the report even if both products match. |
| Change the stack bound to eight bytes | The call graph requires two simultaneous return addresses. |
| Add another valid derivation for a fact after emission | Keep the recipe, image and APB unchanged. Check the new derivation separately. |

## What has been checked

Temporary tools ran the seed expander and recovered planner under x86-64 emulation with modeled Linux calls. Two fresh runs of the planner and expander matched the saved plan and ELF. A separate expansion of the same rows reproduced the complete APX. Both runs regenerated identical APB files for each target.

The fixture checks compared source origins, row order, storage, branch locations and destinations against the saved images. They exercised the label and status edits, the altered jump with an updated digest, missing or mismatched tools, malformed records and incorrect reports. The staged update also reproduced its plan and ELF, including the two branches at row 40. These checks covered the forms in the examples. A general APB reader and writer in Apace and independent build authorization remain open.
