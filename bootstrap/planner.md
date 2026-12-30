# Bootstrap planner

[planner.apace](planner.apace) takes one canonical [revision 0 source file](../docs/bootstrap-profile.md) and produces a [plan](../docs/bootstrap-plan.md) for the [expander](readme.md). It accepts multiple functions, including uncalled definitions, and checks both arms of every conditional. It can plan its own source and the expander's source. See the [rebuild experiment](#provisional-measurements).

## Interface

Use the [bounded entry](../docs/bootstrap.md#a-bounded-host-interface) with 1,048,576 input bytes and 50,331,648 output bytes. The export is `run`, labeled `plan_source`. Supply the actual source length, including the final LF.

- Status 0 returns the complete ASCII plan through the final LF. Only this prefix goes to the expander.
- Status 1 returns a [nine-byte diagnostic](../docs/bootstrap-profile.md#limits-and-diagnostics). Read the category byte, then the source offset and detail as two little-endian words. The stream adapter sends these bytes to standard error.
- Discard partial transfers on host failure. Keep the plan private until the planner succeeds.

## Reading the source

Revision 0 copies function arguments. The large tables stay in `plan_source`. Look for the following loop bindings in its body. The small helpers take scalars, a bounded token or a diagnostic.

| Binding | Work |
|---|---|
| `scan` | Check separators and atoms. Record source positions, parents, child ordinals, subtree ends and a postorder traversal. |
| `grammar` | Assign each node a role, check record and expression shapes, index definitions in ID order and locate the export. |
| `names` | Link value references to parameter types or initializers, `result` to the output type and call names to earlier definitions. Compare names in the source. Expire a binding at the end of its scope. |
| `infer` | Check expressions after their children. Reuse one type number for each distinct array or pair. Check the entry signature before layout. |
| `staging` | Check loop transfers and decide whether each complete update qualifies for staged writes. |
| `slots` | Assign fixed frame offsets and scratch space in words. A read of a name or projection shares the original storage. Keep the entire backing value live through its use. |
| `lower` | Visit the requirement, body and guarantee in execution order. Stage all call arguments before moving any into the callee. Select rows and count image bytes, including the 470 fixed bytes. |
| `writer` | Resolve targets, convert numbers to decimal and write the header and rows. Each step writes one complete field and its separator. |

Nodes start at 1 in source order. Zero represents the file or an absent reference. For node `i`, `ends[i]` is the first index outside its subtree. `post[rank[i]]` is `i`. Even an unfinished prefix with 256 open lists needs at most 524,416 nodes. Each atom and opening parenthesis consumes at least one byte. Separators, closing parentheses and record endings supply a second byte per node except for the still-open lists. Each node table has 524,424 entries, including the sentinel and room for lookahead.

Atom codes 0–4 represent a list, ID, number, ordinary name and `run`. Codes 5–15 are the record keywords from `apace` through `use`. The grammar reuses those numbers for the corresponding list roles. Roles 80–82 represent a parameter, type and expression. Roles 83–86 mark parameter, local, use and call names. Roles 87–93 mark definition ID, use ID, label, word type, natural number, list head and exported `run`.

Type numbers 2–4 represent `bool`, `u8` and `u32`. A composite type uses two words as a key. An array starts with 0 or 1 for byte or word elements and ends with its length. A pair uses both component type numbers. Widths saturate at one word beyond the writable limit so that oversized types reach the layout check without arithmetic overflow.

### Row targets

`targets[i]` records the next row after a node's final operation, including any branch that follows the node. The operation numbers match the [expander](readme.md#reading-the-source). A call refers to the target of the callee's `fn` atom, just before its requirement. A conditional refers to the ends of its arms. Resolve these references only after every target has a row number.

For example, in [bump.plan](fixtures/bump.plan), row 14 is `ifz 32 17`. The true arm sets the byte to zero at row 15 and jumps to row 19 at row 16. Row 17 starts the other arm. This skips the checked addition for input 255. Both paths reach the bounds check at row 19 before the write.

### Bounded loops

Roles 94 and 95 mark the state and cursor clauses. Role 96 marks a step and links it to the nearest enclosing loop. Roles 97 and 98 identify the two binding names. The range and finish lists have roles 42 and 43. The state and cursor enter scope together at the step. Only the state remains visible during finish.

Reserve state, bound and cursor before evaluating the initializer. Evaluate the bound once, set the cursor to zero and emit `head`. The cursor has the bound's word type. The finish expression determines the loop's type even when every step stops early. Check every `next` against the initial state and every `stop` against that finish type.

The planner uses four existing node ends as labels. This keeps a nested loop's transfers local.

| Target | Recorded after | Used by |
|---|---|---|
| Header | Range clause, including cursor initialization | Back edge after `inc` |
| Advance | Last instruction of the whole step | Every `next`, including fall-through |
| Finish | The `finish` keyword, which emits `inc` and the back edge | `head` on exhaustion |
| End | The finish list, including its value | Every `stop` |

A step conditional branches to its second arm on zero. Each arm transfers control, so the first needs no extra jump to a join.

### Staged writes

The [staging rule](../docs/bootstrap-emitter.md#staged-writes) applies separately to each `next`. The planner walks explicit pair constructors and follows each array's `put` chain back to its base. It compares the projection sequence with the path through the enclosing pairs, ending at the original state binding. An alias, a swapped path, a computed array or an implicit pair makes the entire update use a fresh state-sized temporary. Scalar-only states also use this copy rule.

For a qualifying update, `progress` tracks the next free word for that `next`. Reserve a word for each scalar replacement and two words for each write before evaluating its index and value. Check each index immediately after its value. Unchanged arrays take no staging space. The row pass links completed scalar replacements and checked writes in evaluation order, with a separate list per `next`. Only after every evaluation and check succeeds does it walk that list to emit copies and element writes.

In [rotate.plan](fixtures/rotate.plan), the loop starts at row 10. State holds a byte index at offset 20, a byte array at 24 and a word array at 28. The step stages the incremented index first. Row 27 still reads the old index for the byte write. Rows 29, 32 and 38 check the three writes. Rows 39–42 commit the scalar, byte and two words in order. Both word writes target element zero. The last value was computed from the original word. Row 17 stops at row 47, skipping the finish expression at row 46.

## Checks

Compare every source byte through the last LF and every output row, including the header. Feed the successful plan to the expander.

| Source | Expected plan | Rows | Plan bytes | Image bytes |
|---|---|---:|---:|---:|
| [Bump](fixtures/bump.apace) | [bump.plan](fixtures/bump.plan) | 29 | 318 | 913 |
| [Reversal](../docs/fixtures/reverse.apace) | [reverse.plan](../docs/fixtures/reverse.plan) | 73 | 817 | 1,741 |
| [Repeated writes](../docs/fixtures/staged.apace) | [staged.plan](../docs/fixtures/staged.plan) | 47 | 536 | 1,290 |
| [Rotation](fixtures/rotate.apace) | [rotate.plan](fixtures/rotate.plan) | 52 | 586 | 1,253 |

Bump returns an empty stream for empty input. Each one-byte input produces its successor, wrapping 255 to zero. A second input byte must cause adapter exit 64 with no output. For reversal, decode [reverse.hex](../docs/fixtures/reverse.hex) and compare the entire executable. See the [worked offsets and reader failures](../docs/bootstrap-cases.md).

Compare the repeated-write image to [staged.hex](fixtures/staged.hex). Run the [512 inputs and four fault cases](../docs/bootstrap-cases.md#staged-writes). Rotation maps three bytes `a b c` to `b c a`. In the outer word write, change the index immediately after `(u32 7))` from 0 to 1. Expect exit 71 with the scalar and word still zero and all three input bytes unchanged in state. Inspect offsets 20–31 at the fault, before any commit.

To force whole-state copying, wrap the original rotation step's `next` in `(let old (first (second s)) …)` and change the byte write's array operand to `old`. The plan now has 54 rows. Row 44 must be `copy 44 20 3`, transferring all three components together. Repeat the rotation and fault checks with this version.

For each mutation below, expect status 1, empty standard output and the specified diagnostic. Start from the unchanged file each time.

| Source and change | Category | Byte offset | Detail |
|---|---:|---:|---:|
| Reversal, replace the first LF with CR LF | 1 | 9 | 0 |
| Reversal, remove the final LF | 1 | 850 | 0 |
| Reversal, change the first digit of the `flip` target ID from 1 to 0 | 2 | 746 | 0 |
| Bump, replace `255` with `256` | 1 | 357 | 0 |
| Bump, replace `(add value 1)` with `(add value (u32 1))` | 2 | 364 | 0 |
| Bump, replace the binding name after `let` with 129 copies of `x` | 4 | 313 | 7 |
| Repeated writes, replace `(finish bytes)` with `(finish i)` | 2 | 565 | 0 |
| Rotation, replace `(stop (first (second s)))` with `(stop 0)` | 2 | 358 | 0 |

## Provisional measurements

A temporary implementation of the [emitter rules](../docs/bootstrap-emitter.md) supplied the initial plans for both tools. The Apace expander built the planner from its candidate plan under x86-64 emulation with modeled Linux calls. The resulting planner reproduced its own plan and the expander's plan byte for byte. Expanding those outputs rebuilt both executables. A second rebuild reproduced both plans and both images again. The expander's [measurements](readme.md#provisional-measurements) remain unchanged.

| Planner measurement | Count |
|---|---:|
| Canonical source | 67,873 bytes |
| Maximum open lists | 131 |
| Candidate plan | 8,007 rows, 146,413 bytes |
| Requirements and guarantees, including guards and excluding returns | 111 rows |
| Complete image | 125,310 bytes |
| Writable frames including scratch | 172,509,928 bytes |

The candidate header is `plan 0 1048576 50331648 172509928 988 3719`. The first 3,719 rows cover the helpers. On success the first seven passes copy 70,796,796 bytes in total when returning their tables. The writer copies the 50,331,648-byte output once. These counts exclude initialization. A late capacity failure replaces the start of the writer's buffer with the diagnostic and returns only nine bytes.

The [development seed](seed/0/readme.md) preserves the planner plan and expander image used for the [Linux rebuild](seed/0/rebuild.md). Use [planner.map](seed/0/planner.map) to follow individual rows back to source. Independent review of the initial plan and the [hand-encoded reconstruction](../docs/bootstrap.md#rebuilding-from-the-seed) remain open.
