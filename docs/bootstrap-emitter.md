# Apace 0 · Bootstrap emitter

Deterministic emission rules for revision 0 of the [source profile](bootstrap-profile.md) and [Linux x86-64 image](bootstrap-target.md). These rules describe the output of `T`. The planner `P` selects [template rows](bootstrap-plan.md#row-dictionary). The expander `X` implements their encodings. The hand transcription `S` can implement expansion differently if it produces the same bytes.

## Planning a function

Resolve and type the function first. Assign its frame offsets, then walk `require`, the body and `ensure` in that order. Size and emission follow the same traversal. Reserve fixed-width fields for forward targets and patch them once. Emit every branch, even if the condition is constant. No instruction shortening, constant folding, alignment gaps or optional check removal in this revision.

Keep a scratch cursor immediately after the function's result. To reserve a value, take the current offset and advance by its [layout size](bootstrap-target.md#private-calling-convention). Track the high-water mark across all paths. Restore the cursor when a temporary's scope ends. These are translation-time operations. No runtime allocation is needed.

Use two operations on typed expressions.

- `read(e)` returns a stable slot. A name yields its binding. A projection reads the entire pair operand and returns the offset of the chosen component within it. In every other case reserve a fresh result slot and `emit` the expression into it. Retain any backing storage until the consumer finishes.
- `emit(e, d)` writes the whole value into a reserved destination disjoint from the live inputs. Save the cursor on entry and restore it on return. Names and projections copy from `read(e)`. When a rule reads multiple operands, read left to right, keeping earlier slots live.

For a function, `read` the requirement, test it and jump on zero to `E(67)` for `run` or `E(68)` for a private function. Release its scratch. Emit the body directly into the declared result slot. Bind `result` there. Read the guarantee, test it and jump on zero to `E(69)`. End with `c3`. Branches to faults terminate the process. They cannot return to the interrupted instruction.

## Instruction templates

The hexadecimal strings below are complete instruction bytes except for the indicated fields. Instruction semantics follow [Intel's instruction set reference, volume 2](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html). The [worked image](bootstrap-cases.md) gives the expected bytes for a complete example.

`U(x)` emits a four-byte unsigned word, least significant byte first. For a target at file offset `t` and a displacement field starting at `p`, `R(t)` emits `t − (p + 4)` as a signed four-byte word. Check the [displacement limits](compiler-examples.md#relinking-an-unchanged-caller) before encoding. Every branch or call uses this width, even for a nearby label. Record all targets and require instruction boundaries of the intended kind, including a function entry for a call.

In slot operands, `a`, `b` and `d` are nonnegative byte offsets from `RBP`. Use 32-bit scalar operations. Values in slots survive a call. Flags are consumed immediately by the indicated branch or condition instruction.

| Operation | Bytes |
|---|---|
| Set slot `d` to constant `v` | `c785 U(d) U(v)` |
| Load `a` into `EAX` | `8b85 U(a)` |
| Load `b` into `ECX` | `8b8d U(b)` |
| Store `EAX` into `d` | `8985 U(d)` |
| Test `a` for zero | `8b85 U(a) 85c0` |
| Jump, jump if zero, jump if nonzero | `e9 R(t)`, `0f84 R(t)`, `0f85 R(t)` |
| Call, return | `e8 R(t)`, `c3` |

Copy a value of size zero or a slot onto itself with no bytes. For four bytes, load `a` and store into `d`. For a larger disjoint copy of `k` words, emit `8db5 U(a) 8dbd U(d) b9 U(k) f3a5`. Use the whole padded size. Every other overlap is an emitter error.

### Scalars

Emit literals with the constant template. For `not` load the operand into `EAX`, emit `83f001` and store. For each operation below read both arguments, load the left into `EAX` and the right into `ECX`, then emit the row.

| Form | Bytes after loads |
|---|---|
| `add` | `01c8 0f82 R(E(70))` |
| `sub` | `29c8 0f82 R(E(70))` |
| `mul` | `f7e1 0f82 R(E(70))` |
| `eq` | `39c8 0f94c0 0fb6c0` |
| `le` | `39c8 0f96c0 0fb6c0` |
| `gt` | `39c8 0f97c0 0fb6c0` |

Unsigned carry reports addition overflow, subtraction borrow or a nonzero high word from multiplication. For each arithmetic row on `u8` also emit `3d ff000000 0f87 R(E(70))` to reject a low word above 255. In all six rows finish by storing `EAX` into `d`. Comparisons produce a full word containing 0 or 1.

### Arrays

Let `n` be the declared element count, `a` the array offset, `i` the slot of the index and `v` the slot of an element.

1. **Fill.** Read the initializer once. Emit `8b85 U(v) 8dbd U(d) b9 U(n)`. For an unaligned byte count in a byte array, set the final padded word at `d + n − (n mod 4)` to zero with the constant template. Finish with `f3aa` for bytes or `f3ab` for words. A zero count still evaluates the initializer.
2. **Bounds.** After reading all operands, emit `8b8d U(i) 81f9 U(n) 0f83 R(E(71))`. Only a valid index may proceed. This leaves the index in `ECX`.
3. **At.** After bounds, emit `0fb6840d U(a)` for bytes or `8b848d U(a)` for words. Store `EAX` into `d`.
4. **Put.** After bounds, copy `a` to `d`. Use the element write below. The copy may clobber the index register.
5. **Element write.** Emit `8b85 U(v) 8b8d U(i)` followed by `88840d U(d)` for bytes or `89848d U(d)` for words. This operation requires a checked, unchanged index and a destination array of the checked extent.

### Bindings and control

| Form | Emission order |
|---|---|
| `let` | Read the initializer. Bind its slot through the body and emit the body into `d`. |
| `pair` | Emit the first value into `d` and the second into `d + size(first)`. The first evaluation completes even if only the second component will be projected. |
| `call` | Read **all** arguments into caller slots before touching callee storage. Copy them into parameter slots in order. Call the recorded function entry. Copy its result into `d`. |
| `if` | Read and test the condition. Jump on zero to the second arm. Release condition scratch. Emit the first arm into `d`, jump to the join, then emit the second arm into `d`. Both arms start at the same scratch cursor. |
| `and`, `or` | Emit the left operand into `d` and test it. Jump to the join on zero for `and` or nonzero for `or`. Emit the right operand into `d`. |

A later argument can call the same callee as the enclosing expression. Staging prevents that inner call from overwriting an argument already prepared for the outer call. Likewise a call result must survive a second call used in the next operand.

### Bounded loops

Reserve fresh state, bound and cursor slots in that order. Emit the initializer into state and then the bound into its slot. Set the cursor to zero. Bind the step's two names to state and cursor.

```text
header   8b85 U(cursor) 8b8d U(bound) 39c8 0f83 R(finish)
         step
advance  ff85 U(cursor) e9 R(header)
finish   emit the finish expression into d
end      continue with the enclosing expression
```

Step `let` uses the ordinary binding rule. Step `if` uses the ordinary test and second-arm branch. Omit the first arm's join jump because every step terminates in a transfer. A `stop` emits its answer into `d` and jumps to `end`. A `next` performs the update below and jumps to `advance`, even if that label is immediately next. At finish only the state binding survives. Each nested loop owns a fresh set of labels.

#### Staged writes

Choose the rule separately for each `next` before reserving any update slots. The size pass and emission must make the same choice. Staging applies when the state contains at least one array and the **whole update** has this shape.

- Each pair in the state type has an explicit `pair` constructor in the update. Visit its first child before its second.
- Each array leaf is its own state path with zero or more `put` operations around it. Follow the array operand of each `put` back to the exact path. For a root array this is the state name. For a component it is the corresponding sequence of `first` and `second` projections from that name.
- Scalar replacements, indices and element values are ordinary typed expressions. They may read any component of the old state.

If the test fails, reserve one fresh state-sized slot, emit the entire update there, then copy it over the old state. This includes scalar-only states, an alias in place of an array path, swapped array paths and a computed replacement array. These are valid programs. Apply ordinary emission to `put` outside the qualifying chains, including the two writes in [`exchange`](bootstrap-cases.md#expanding-the-inner-update).

For a qualifying update, walk the leaves twice.

1. **Evaluate and check.** For each scalar reserve a fresh slot and emit its replacement there. For each array visit the chain from the innermost `put` outward. For each write reserve a fresh index slot followed by a fresh value slot. Emit the index, emit the value, then check the index against that array's length **before evaluating the next write**. Keep all staged slots live. An unchanged array needs no slots. A fault stops the step with the entire old state intact.
2. **Commit.** After every leaf succeeds, revisit the same leaves and writes in the same order. Copy each scalar from its slot. For each `put` emit one element write to the state array using its saved index and value. Skip unchanged arrays. Release the staged slots together. Never copy a whole array to apply a qualifying chain.

In revision 0, `s` scalar replacements and `w` element writes retain `4s + 8w` bytes of scratch through the commit. Include temporary expression storage in the peak as usual. Existing nesting, storage and image limits apply. A staging allocation that exceeds a limit reports the usual capacity failure.

For example, this step swaps two bytes in one iteration.

```lisp
(next (put (put bytes 0 (at bytes 1)) 1 (at bytes 0)))
```

Starting from `[17, 34]`, the second value reads 17. Both reads finish before the first store. If both indices select the same element, **the last write wins**. Preserve every earlier evaluation, check and write even when its value will be overwritten. No proof of distinct indices is required.

Deferral is safe because the loop owns private state, component ranges are disjoint and only the enclosing `put` consumes each intermediate array in a chain. Explicit reads of intermediate results inside an index or value still use ordinary expression rules. Initializers, calls, nested loop states, `stop` and `finish` keep their usual copy rules. See the [staging cases](bootstrap-cases.md#staged-writes).

## Measuring the seed

Record the bytes for the headers, exit routines, adapter and each function separately. Count each source operation, emitted instruction, patch and peak scratch cursor. A complete file has 470 fixed bytes plus all function bodies. For example, one checked `u32` addition with operands already in slots costs 26 bytes. A byte addition adds 11 more. Operand evaluation and result movement into another slot are separate costs.

The size of a *generated* image measures this baseline emitter. Account separately for the hand encoding of the expander, its fixed template data and the [initial plan](bootstrap-plan.md#deriving-the-first-plan) of the planner. The [digit reader experiment](bootstrap-cases.md#a-hand-encoding-experiment) measures one operation in both encodings. The [plan measurements](bootstrap-cases.md#what-the-plan-costs) include its textual rows.
