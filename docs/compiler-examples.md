# Apace 0 · Compiler and bootstrap cases

These fixtures exercise the [compiler architecture](compiler.md) and [reconstruction recipe](bootstrap.md#rebuilding-from-the-seed). They specify expected results for future implementations.

## A program small enough for the seed

Give the complete source to the planner and the later native compilers. Give the [corresponding plan](fixtures/reverse.plan) to the hand-encoded expander and each rebuilt expander. The resulting program accepts up to two bytes. Reverse a pair, pass a single byte through and preserve empty input. A seed that only reproduces the planner cannot pass this test.

The layout below is for reading. The [canonical fixture](fixtures/reverse.apace) uses [canonical serialization](graph.md#text-in-git) with a final LF. The two IDs are already in the required order. Compare the translator's output against the [expected image](bootstrap-cases.md#reversal-image).

```lisp
(apace 0)

(fn @10c2a6fd09ac47038126bd6856af5c77
  (label exchange)
  (export)
  (contract
    (in (src (array u8 2)))
    (out (array u8 2))
    (require true)
    (ensure
      (and (eq (at result 0) (at src 1))
           (eq (at result 1) (at src 0)))))
  (body
    (put (put src 0 (at src 1)) 1 (at src 0))))

(fn @be55317a27744f08a522b08f10bb2f76
  (label reverse_input)
  (export run)
  (contract
    (in (input (array u8 2)) (used u32))
    (out (pair u8 (pair (array u8 2) u32)))
    (require (le used (u32 2)))
    (ensure
      (and (eq (first result) 0)
        (and (eq (second (second result)) used)
          (let bytes (first (second result))
            (if (eq used (u32 2))
              (and (eq (at bytes 0) (at input 1))
                   (eq (at bytes 1) (at input 0)))
              (and (eq (at bytes 0) (at input 0))
                   (eq (at bytes 1) (at input 1)))))))))
  (body
    (use flip @10c2a6fd09ac47038126bd6856af5c77)
    (pair 0
      (pair (if (eq used (u32 2)) (call flip input) input)
            used))))
```

The canonical stream is 851 bytes. Counting each terminating LF, the header takes 10 bytes, `exchange` takes 258 and `reverse_input` takes 583. The records start at offsets 0, 10 and 268. Reordering the records in a readable project must reproduce those same bytes when serialized.

Check all 65,793 input streams of length zero through two against an independent reversal. For the pure function also vary the unused storage. There are 65,536 possible arrays at each of the three admitted lengths. In every case the status must be zero, the length must be unchanged and the entire array must meet the guarantee.

| Input to the adapter | Required behavior |
|---|---|
| End of input immediately | Success, zero bytes written. |
| `[17]` | Write exactly `[17]`. |
| `[17, 34]` in one or two reads | Write `[34, 17]` in either case. |
| `[0, 255]` | Write `[255, 0]`. Neither value marks end of input. |
| `[17, 34, 51]` | Refuse excess input before calling `run`. |
| Output accepts one byte and the next write fails | Report host failure. Discard the captured prefix. |

Change `flip` to reference a missing ID. Reject it even if the supplied test streams all contain one byte. Change the private function's ID and its reference together so the helper sorts after the caller. The translator reports an unsupported ordering. The general compiler must resolve the call.

## Carrying an array through a loop

In `exchange`, the second `put` reads the original byte zero **after** the first `put`. Overwriting `src` too early returns `[34, 34]` for `[17, 34]`. This error changes the result on all 65,280 pairs with unequal bytes. The final postcondition also needs the original bytes. Check the returned value directly even if a faulty code generator accidentally corrupts the contract's view of the input too.

Now use this loop inside a separate function on a two-byte array.

```lisp
(loop (bytes input) (i (range (u32 2)))
  (next (put bytes i (at bytes (sub (u32 1) i))))
  (finish bytes))
```

Starting from `[17, 34]`, the first step produces `[34, 34]`. The second reads the **current** byte zero, so the result remains `[34, 34]`. The loop can reuse its state storage after reading the needed byte. If the surrounding expression also returns `input`, that value must still be `[17, 34]`. Repeat with a large array and a long sequence of updates. Measure initial copies separately and require no full-array copy per step for this eligible pattern.

## Writing a word

The translator must emit every byte of a `u32` using only the [initial operations](bootstrap.md#the-translator-subset). Start with the value as a remainder and four zero bytes. Visit weights `2^31` down to `2^0`. Whenever the remainder is at least the weight, subtract it and add the corresponding bit value to its byte. The weights can be stored as constants. Each bit contributes at most once. No intermediate byte exceeds 255.

| Unsigned value | Four bytes, least significant first |
|---|---|
| 0 | `00 00 00 00` |
| 255 | `ff 00 00 00` |
| 256 | `00 01 00 00` |
| 305,419,896 | `78 56 34 12` |
| 4,294,967,295 | `ff ff ff ff` |

When reading decimal literals, check the next digit before multiplying the prefix by ten. A prefix below 429,496,729 can take any digit. At that prefix allow at most 5. Reject `4294967296`, a redundant leading zero and an empty literal. The [decimal byte reader](execution-examples.md#reading-a-decimal-byte) exercises the same distinction at a smaller width.

## Relinking an unchanged caller

Use a test relocation with a signed four-byte displacement relative to the end of the field. The field starts at image offset 28 and ends at 32. The referenced function starts at 80. The linker writes `30 00 00 00` for the distance 48.

Grow a preceding object by 32 bytes while keeping the caller in place. The target now starts at 112. Reuse the caller's object and write `50 00 00 00` in the new image. The unlinked object still refers to the target ID. A previously linked copy contains the wrong address.

For a backward reference from 32 to 0, write `e0 ff ff ff`. With unsigned operations, compute a negative displacement of magnitude `m` as `4294967295 − (m − 1)` after checking its range. Permit magnitudes up to `2^31` backward and `2^31 − 1` forward. Reject either limit plus one before writing the field.

Repeat with [`plan_write`](graph-examples.md#planning-a-write). Change the helper implementation while keeping its contract. Recheck the helper, retain the caller proof when it used only that contract and relink as needed. If a later backend inlines the helper, regenerate the caller's code too.

## Removing redundant checks

Use these cases to qualify [check removal](compiler.md#removing-runtime-checks) in the general compiler. Keep the existing bootstrap artifacts as baselines. The layouts, reports and optimized counts below describe test expectations.

### Eliminating a repeated read

In [`reads.apace`](../compiler/fixtures/reads.apace), `main` passes the same 1 MiB array to `read` at offsets 0 through 1,023. The helper requires an in-range offset, reads the byte and compares the answer with another read of that byte. The [recorded B2 trace](../compiler/readme.md#measuring-array-calls) for `abc` saw 2,048 input bytes read by the program. The [unused tail remains zero](bootstrap-target.md#entry-adapter). XOR of the first 1,024 bytes gives the single output byte `60` in hex.

Select just `run` as the root and keep the helper out of line. Count the four original sites inside `read`. There is one check per contract predicate plus one bounds check at each `at`. Restrict the report to the helper, excluding the adapter, the caller and any target-specific checks. Use [short handles](verification.md#what-an-agent-exchanges) for this build, its sites and the supporting records.

```lisp
(checks 0
  (build b0)
  (scope read)
  (summary (eliminated 4) (retained 0) (introduced 0))
  (site entry_test (eliminated calls_fit))
  (site body_at (eliminated byte_access))
  (site return_test (eliminated same_value))
  (site return_at (eliminated (inside return_test))))
```

- `calls_fit` covers the sole call. Every cursor is below 1,024 and the array extent is 1,048,576. The helper reads the fixed array including the zero-filled tail. Replacing its bound with the three-byte input length would change this program.
- `byte_access` binds the checked offset and array to the actual borrowed storage, one-byte stride and full-width address calculation. The call establishes the bound even when the entry test is absent.
- `same_value` uses the helper body, its unchanged inputs and the return mapping. The contract compares the byte with itself. Removing that computation removes its nested access too.

For a scalar lowering with one byte load per body execution and no other reads of the input array, expect 1,024 bytes read by the optimized program. Count accesses to the input range separately from adapter I/O and parameter traffic. The [reference model](resources.md#source) still charges 1,024 body reads and 1,024 check reads. Four eliminated sites do not mean four fewer loads.

Now withhold just the optional evidence for dropping the body guard at the borrowed load. Retain the original checked load with its own validated lowering. Keep the source proof. Expect three sites eliminated and one retained. The new build replaces the `body_at` row with the following record.

```lisp
(site body_at
  (retained missing_evidence)
  (placement checked_load)
  (claim index_in_range)
  (goal map_index_to_load))
```

Here `index_in_range` is established. The open goal links it to the operand used by the proposed unchecked instruction. The checked load still reads one byte. If the backend cannot justify even the checked address calculation, it has no qualified fallback.

### One validation for many searches

Repeat the [eight-zero search](resource-examples.md#four-reads-or-forty-one) for key zero. The reference invocation has four pivot reads, 22 reads checking sortedness and 15 reads checking the returned partitions. Every recursive child is a contiguous subrange of an already sorted slice.

| Path | Work for one search |
|---|---|
| Full reference evaluation | 41 explicit element reads |
| Fresh external slice, original sortedness test at entry, internal contracts removed | 14 neighbor reads and four pivot reads |
| Internal caller already proving sortedness of this slice, contracts removed | Four pivot reads |

These counts follow the specified expressions. They exclude decoding and make no physical load or timing claim. For `k` repetitions on the same stable input within one admission, the second plan needs `14 + 4k` reads if it validates once. After that admission ends, submit `[7, 2, 0, 0, 0, 0, 0, 0]` at the same address. The pointer and length still match. Expect `outside_domain` and no pivot read. An internal caller passing that unsorted slice instead violates its call obligation.

### One range test for four bytes

Use the [standard reader](fixtures/stdlib/binary/binary.apace) and [range predicate](fixtures/stdlib/bounds/bounds.apace). Let `L` be the logical slice length. On the success edge, combine the predicate's exact guarantee and the loop cursor bound.

```text
pos + 4 ≤ L
0 ≤ i ≤ 3
0 ≤ pos + i < L ≤ 4294967295
0 ≤ 8i ≤ 24 < 32
```

The addition, byte index, multiplication and shift are safe on that edge. With the target access proof, remove their fault checks. Keep the decision that returns `none` for missing bytes. The caller can pass any `u32` position. Forming `pos + 4` as a checked machine sum before the test would fault at 4,294,967,295. The actual predicate compares against remaining space after checking the start.

| Input bytes in hex | Position | Required result |
|---|---:|---|
| `78 56 34` | 0 | `none` without a byte access |
| `78 56 34 12` | 0 | `some 305419896` |
| `99 78 56 34 12` | 1 | `some 305419896` |
| `78 56 34 12` | 4,294,967,295 | `none` without a byte access |

Place the last valid byte at the end of the permitted range. Reject a proposed eight-byte load that crosses it, even if the code masks off the upper half. Moving the fourth byte load before the success edge fails on the three-byte input. Replacing four loads with one four-byte load needs separate evidence for the actual range, byte order and potentially unaligned start.

### Replay and failure cases

| Change | Required decision |
|---|---|
| Add an entry to a helper previously reached only by verified calls | Recheck caller coverage. Validate the new route or keep its guarded version. |
| Inline a safe operation into two paths, only one covered by a proof | Keep the other guard. Count the original site as retained and show both placements. |
| Reuse the [byte addition proof](verification-examples.md#proving-a-byte-addition) after hoisting the addition before its guard | Reject the rewrite. The original still refuses `255, 255, 1` normally. |
| Mutate `read` to return the byte XOR 1, leaving its guarantee intact | Reject the source. A diagnostic execution must report the first failing guarantee at offset zero. |
| Remove the outer contract from the report but claim its nested access vanished with it | Reject the incomplete account. Recover the expected sites from the original lowering. |
| Change the element stride or borrowed base after removing a bounds check | Recheck the access mapping. Reuse any still-valid source inequalities. |
| Use a guard as fallback despite an exceeded target budget | Reject that build against the issued budget. The source result remains separate. |
| Delete caches and replay the pinned optimized build | Recover the same decisions and bytes. Missing required evidence blocks that replay even if a fresh checked build would succeed. |

## Checking the first backend

Run these checks on the general compiler before its first native release. Use a test adapter for pure entries with other signatures. Pin each entry ID, value encoding and expected domain. Include the adapter in the tested build inputs.

| Case | Oracle and coverage |
|---|---|
| Two-byte program above | Reverse all admitted streams independently. Compare the pure result including unused bytes. |
| [Write planner](graph-examples.md#two-edits-against-the-same-snapshot) | Compare all 8,421,376 admitted triples with mathematical addition and the size bound. Confirm the combined edits fail before the illegal call executes. |
| [ID reader](graph-examples.md#reading-apaces-own-ids) | Test all byte values at each of 32 positions in an otherwise valid ID. Use the separate [fold proof](verification-examples.md#proving-a-fold) for the general claim. |
| [Execution cases](execution-examples.md#conformance-cases) | Match normal values, skipped branches, first faults and structural failures. Compare the decimal reader with canonical byte spellings. Preserve both versions of an updated array. |
| [Evidence cases](verification-examples.md#reuse-and-replay-cases) | Supply stale, incomplete and circular proofs. Compare checker results on clean and warmed inputs. |
| [Check removal](#removing-redundant-checks) when enabled | Compare guarded and optimized results. Replay the site report, the fallback and the rejection cases for each supported rewrite. |

Run positive and negative fixtures. For a rejected source, check the failure before release. For diagnostic execution, match the reference failure and location. A bad source that happens to produce a convenient native answer is still invalid.

## Reconstruction failures

| Injected change | Required result |
|---|---|
| Add a build timestamp or use discovery order for layout | A repeat build with different time or traversal exposes any byte difference. Stop qualification. |
| Different instructions from the revision 0 translator and a later compiler | Compare behavior across backends. Require byte equality at the repeated stages named in the recipe. |
| Alter a supplied row without changing its width | Require reproduction of the entire root plan and check the [source correspondence](bootstrap-plan.md#deriving-the-first-plan). Structural validity alone is insufficient. |
| Consistently miscompile the two `put` operations | Self-builds might agree. The reversal oracle must catch the bad result. |
| Stop after a valid prefix of the compiler source | Report missing required input or a malformed record. Never replace the selected tool. |
| Exhaust an expression table or output budget by one | Report the limit and discard the partial output. Repeat at the exact limit. |
| Delete all derived files and disconnect the network | Reconstruct from the retained seed and declared inputs. |
| Omit an intermediate compiler required to read a later feature | Identify the first unsupported source and the missing build step. |
| Modify the checker to accept an invented premise | The negative evidence fixture must block qualification even if every self-build agrees. |
