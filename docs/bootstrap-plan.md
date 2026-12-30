# Apace 0 · Native emission plan

Proposed revision 0 of the exchange between the [planner and expander](bootstrap.md#the-initial-trust). This is a temporary file for reconstructing the first tools. Each row names an existing [emitter template](bootstrap-emitter.md). The expanded image must still satisfy the original [target rules](bootstrap-target.md) byte for byte.

**The planner chooses the operations. The expander assigns byte offsets.** A reviewer following a call can check which function it reaches without hand-computing a displacement. There is no instruction interpreter in the resulting program.

## Bytes on disk

Use ASCII. Separate tokens with one space. End every line, including the last, with one LF. No indentation, empty lines, comments, CR, extra spaces or trailing data. A number is a decimal `u32` with no leading zeroes except `0`. Reject overflow before multiplying the prefix by ten.

The first line is `plan 0 N M W B J`. The remaining lines are rows numbered from zero in file order. Row numbers are implicit. The [reversal plan](fixtures/reverse.plan) starts with these lines.

```text
plan 0 2 2 60 24 27
set 8 1
guard 8 68
set 12 0
set 20 1
at8 0 20 2 16
check 12 2
copy 0 8 1
write8 16 12 8
```

`N` and `M` are the input and output array lengths of the **program being built**. `W` is its total writable extent. `B` is the offset of the `run` frame. `J` is the first row of `run`. Derive all five from the selected source, including uncalled definitions. For the example, `run` starts at row 27 and writable offset 24. Never infer a capacity from the length of a sample input.

Use the [profile's layout](bootstrap-target.md#private-calling-convention). Offsets `a b d v i cur bound` are byte offsets from the writable base. `n` counts elements, `k` counts four-byte words, `x` is a literal, `s` a failure status and `j` a target row. In an operation name replace `w` with `8` or `32`, so `add8` and `add32` are distinct tokens. No raw-byte escape, external reference or arbitrary patch is available.

## Row dictionary

| Line | Emit in order | Bytes |
|---|---|---|
| `set d x` | Constant into `d` | 10 |
| `copy a d k` | Copy `k` words from `a` to `d` | 12 for one, 19 for more |
| `guard a s` | Test for zero and jump on zero to `E(s)`, with `s` one of 67, 68 or 69 | 14 |
| `ifz a j`, `ifnz a j` | Test and branch on zero or nonzero | 14 |
| `jump j`, `call j` | Direct jump or call | 5 |
| `r` | Return | 1 |
| `not a d` | Load, invert the boolean, store | 15 |
| `eq a b d`, `le a b d`, `gt a b d` | Both loads, unsigned comparison, store | 26 |
| `addw a b d`, `subw a b d`, `mulw a b d` | Both loads, checked operation, store | 37 for bytes, 26 for words |
| `fillw v n d` | Fill from the initializer slot, including any padding rule | 19 plus 10 for a byte count with padding |
| `atw a i n d` | Bounds check on `i`, indexed load from `a`, store into `d` | 32 for bytes, 31 for words |
| `check i n` | Bounds check for a pending write | 18 |
| `writew v i d` | Element write at the previously checked index | 19 |
| `head cur bound j` | Loop header comparison and branch to finish | 20 |
| `inc cur` | Increment the cursor | 6 |

Use exactly the [revision 0 traversal](bootstrap-emitter.md#planning-a-function). Emit rows in function ID order. Each function starts at row zero or just after an `r` and ends with `guard a 69` followed by `r`. The requirement emits its own `guard`, 67 for `run` and 68 otherwise. Evaluate arguments before moving them into parameter slots. Omit zero-sized copies and self-copies. Every other copy is disjoint. The loop advance is `inc` followed by `jump`. Never drop a fall-through jump that the emitter includes.

An ordinary `put` produces `check`, any required copy and `writew`. For a [staged `next`](bootstrap-emitter.md#staged-writes), emit one `check` immediately after each index and value, innermost `put` first. After the entire update succeeds, emit the scalar commits and one `writew` per checked write in traversal order. Use each write's saved slots, including for repeated indices. This uses the existing row dictionary. The planner decides which updates qualify.

The planner can number rows on a size pass and regenerate the same walk with resolved targets. This avoids patching variable-length decimal fields in text. Count the native bytes too. A source layout failure must still point to the responsible source form with the [original diagnostic](bootstrap-profile.md#limits-and-diagnostics). The planner writes neither ELF structures nor instruction bytes.

## Expansion

1. **Read.** Check the header, final LF, exact spelling, numeric ranges, row arities and overall limits. Require at least one function. Validate `W` and `B` as multiples of four and `B + round4(N) + round4(M) + 12 ≤ W`. Do every bound check before advancing or rounding. Use the target's recorded image and writable limits.
2. **Size.** Start the file cursor at 321. Record each row's starting byte offset, then advance by its dictionary size. Reserve 149 bytes for the adapter. Require `guard a 69` immediately before each `r` and require a final `r`. Record the start of each function. The adapter starts at `A` immediately after the last row. The file length is `F = A + 149`.
3. **Resolve.** Require `J` to be a function start. A `call` targets the start of a strictly earlier function. All other row references stay inside their own function. Every target must exist. Fixed fault branches use the target's exit entries. If a displacement begins at file offset `p`, encode `target_offset − (p + 4)` in the signed four-byte range.
4. **Check operands.** Check scalar slot alignment and four-byte extent within `W`, including index and initializer slots. For an array with a stated element count check its full padded range. For a write check the aligned base within `[0,W]`. Check positive copy lengths and both disjoint ranges. Reject invalid guard statuses. A zero-length array may start at `W`. A later write is safe only with the corresponding successful bounds check.
5. **Emit.** Construct the fixed header and exits from `F W A`. Expand rows in order at their recorded offsets. Derive the adapter operands from `N M B` and the byte offset of row `J`. Check each emitted width and the complete final count. Make the resulting prefix available only on success.

The expander can reread the input to resolve forward references. One offset per row suffices. A pass can find the end of each successive function before resolving its branches. With the provisional 16 MiB image limit, spare high bits in a temporary offset word can mark function starts. Mask them before using an offset.

The expander checks the structure of its input. It cannot establish source correspondence, correct control flow or that a `write8` is dominated by a check on the right array. A hostile plan can produce an unsafe native program. Only expand the audited root plan or an approved planner's output for reconstruction. Keep process isolation and source qualification separate. On invalid plan data return status 1 with an empty result prefix. Treat an expander refusal after successful planning as an internal reconstruction failure. Never report it as invalid Apace source.

## Capacity

Write `L` for the translator's **image** limit. Use `3 × L` bytes for the plan exchange. Under the provisional limits, each non-return row takes at most three times its emitted width. For example, `jump 16777215` with LF is 14 bytes for a five-byte instruction. A return takes two bytes for one. Slots use at most nine digits, literals at most ten and row numbers at most eight. The header fits within the allowance for the fixed 470 image bytes. Recheck this bound if limits, dictionary or encoding change.

| Tool | Input capacity | Output capacity |
|---|---|---|
| Planner `P` | 1,048,576 source bytes | 50,331,648 plan bytes |
| Expander `X` and its hand encoding `S` | 50,331,648 plan bytes | 16,777,216 image bytes |

These are two [ordinary bounded entries](bootstrap.md#a-bounded-host-interface). Feed only the successful prefix to the next process. The input, output and a conservative four-byte offset per possible row already reserve 128 MiB for `X` at these limits. That excludes scalar slots, temporary arrays, other frames and the return stack. Measure the actual peak against the storage limit, including any full copies. A file-size bound alone cannot show either tool fits.

## Deriving the first plan

The first planner cannot generate the input used to create its own first image. Keep the canonical source of `P`, its proposed plan `H` and a review listing together. The listing maps each row range back to its function ID, part and expression path. Show frame and scratch allocation, bindings, all checked array updates, labels and their row numbers. The listing is outside the plan bytes.

To reconstruct without any existing compiler, draw the frame table from signatures in ID order. Walk each function with the [slot rules](bootstrap-emitter.md#planning-a-function), entering rows on a numbered sheet. Keep forward destinations symbolic on the sheet until the target row is known. Check high-water marks, then substitute decimal row numbers and write the header. An independent reader should be able to derive the same bytes from the source without running the proposed planner.

Any tool may suggest a listing during development. Its output has exactly the same review burden as hand-written rows. Account for `H` as executable input. A plan that reproduces itself could still be wrong. The [rebuild comparisons](bootstrap.md#rebuilding-from-the-seed) check consistency, and a separate audit checks that the supplied rows implement the stated source.
