# Structured projection

[project.draft](../project.draft) and these modules form one process program. The [structured checker](../product.draft) runs it in a private directory with the compiler-checked canonical source and the selected group of functions. See [Check structured values](../readme.md#check-structured-values) for the command and supported inputs.

The parser reads record shapes from the canonical source and functions from the group. The translator allocates a tree for each input and, when the guarantee or comparison needs it, one for an arbitrary candidate result. Scalar leaves name parameters or expressions. Value IDs start at one, leaving zero for a missing value. Trees can share subtrees, so an update to a tracked array builds a fresh value.

The evaluator visits operands in source order. A stack frame holds the syntax node, call frame, guard, resume phase, two intermediate values, argument offset and a function or record ID. A zero guard means unconditional execution. Adding 4096 to a boolean value ID negates the guard. Nested guards become scalar bindings. A guarded operation gets a harmless default outside the selected path. When writing the nested `let` expressions, the translator retains operations that can fault, even if their values go unused. A full safety check can reuse a helper’s separate proof as described below.

The translator emits one scalar function per check. The [probe driver](../probe.draft) expects that function after the [entry point](../probe.apace). It checks the target ID and row boundaries, writes both definitions in ID order for the pinned compiler and sends the same function row to the scalar checker only after compilation succeeds. For comparisons the two compilations can run together. Identical probes need one compilation. The report fingerprints the original probe bytes. The driver uses the enclosing invocation’s compiler and scalar worker and does no further call discovery for this generated function.

The translator writes the helper list and lowers the selected function in one pass over the parsed program. The driver can check the caller while it checks the helpers. It splits the ordered helper list into at most two contiguous groups per version, each with its own workspace and the same pinned translator and entry point. The driver waits for every group before using the caller result. It checks the base first, then the draft, and reports the first failure in helper order regardless of which worker finished first.

For a counterexample, the [concrete evaluator](concrete.draft) can run the function on the reported inputs. It checks the requirement, computes the returned value and evaluates the guarantee. A failed guarantee reports the first false conjunct. A fault in the guarantee is distinct from a fault in the body. For changed answers the driver can reconstruct each version independently.

Option inputs use their presence tag even when the input tree has space for a payload. A byte window starts at the reported offset. Replay checks the full array bounds before subtracting the offset and reads only bytes inside the captured window.

If the evaluator cannot confirm the failure or recover an answer, the driver can fix the original inputs and ask which candidate result equals the body. This symbolic replay also distinguishes faults that occur only on a proposed result. Neither method changes the proof verdict.

## Safety and loops

For a single check with literal `(ensure true)`, the body only has to run without faults. The translator evaluates it under the original requirement and returns the success classification. A large array can be represented by its length. Both `at` and `put` check the index under the active guard. A read with no tracked contents yields an unobserved value. It can be discarded, but requesting its scalar value, a component or its length stops translation. Zero filling is only a way to print a concrete witness.

The driver checks the entire acyclic helper group before it accepts a proof. A full safety check evaluates each direct call’s arguments and requirement under the caller’s guard. Once the requirement holds, the helper’s own check covers faults inside its body, including nested calls. The translator keeps the helper computations needed by later checks, such as the new block length after appending a word. It can discard unused computations and omit repeated bounds and requirement checks inside that body. A failed or unresolved helper still blocks a proof of the caller.

For an unsigned addition inside such a body, the translator uses `x <= ~y` to guard the sum. The helper’s proof guarantees that this holds whenever the source evaluates the addition. On paths that skip it, a sum that would overflow yields zero and the result is unused. Repeated increments can therefore share the same guard across branches. This optimization is disabled for comparisons, replay, prefix checks, independent reads and abstract equalities.

For a safety check, subtraction has two parts. The translator checks `y <= x` under the original path guard. It binds the value of `x - y` using only that arithmetic condition and substitutes zero when the difference would underflow. This keeps later checks independent of unrelated branch conditions in [mach_location](../../../apps/inspect/macho.apace). The [tests](../tests/buffers.apace) distinguish a reached subtraction that underflows from a skipped one.

[Loop translation](expressions.draft) evaluates the initial state and bound once. For at most 64 iterations, it carries separate optional values for the next state and the first stop answer. A skipped iteration keeps the previous pair. A path that has stopped cannot execute a later step or the finish expression. A variable bound needs a dominating literal cap on the same binding.

For larger or unbounded ranges, the full check can handle a length-only buffer that every step carries forward and that `finish` returns directly. It checks the step for an arbitrary index below the limit. The only observed property of the incoming state is the fixed length, which the step preserves. Thus the check applies to every iteration. A stop answer, observed state contents or a different finish expression prevents this argument. The extra index follows all source arguments in the projection.

If full translation fails, the driver can retry a literal-true safety check through the first untracked read or the first iteration of a loop it cannot expand. The requirement is always translated in full. The retry retains path guards, including the nonempty range test. Only a concrete body fault transfers. The driver discards every other outcome of this retry.

## Bounded first input

After a work limit on a single safety check, the driver can split the first projected `u32` parameter into cases. It first checks the requirement alone with that parameter replaced by `max(p1, 32)`. This covers every value from 32 through the largest word. Only an `empty_domain` result permits the split. The scalar checker checks requirement faults before checking emptiness.

The driver then fixes the parameter to each value from 0 through 31, leaving every other parameter unrestricted. Every case must be established or have an empty domain, and at least one must be established. A failed case leaves the original work limit in place. The JSON object labelled `bounded_input` identifies the parameter, the exclusive limit and the number of values that admit at least one input. These figures describe the partition. They do not count full input tuples.

The [negative controls](../tests/buffers.apace) have faults at 31 and 32, on either side of the split. The [split test](../tests/product.draft) fixes the subtraction in `late_fault` and checks that all 32 cases pass. The compiler's [conditional](../../../compiler/macos/arm64.apace) now specifies the exact increase in block length. Its proof uses [induction](../induction/readme.md).

## Independent reads

For a literal `(ensure true)`, the driver can retry with independent reads if the original requirement is exact. It compares the parameter count before and after translating the requirement. A requirement that consumes fresh values cannot use this retry. Otherwise, two independent reads of one location could disagree and make an empty input domain appear nonempty. Bounds on scalar token indices and array lengths, as in [same_word](../../../compiler/c/specialize.apace), need no fresh values.

Each read from a large input array still checks its index. The translator supplies fresh scalar parameters for the values read, allocating record fields on demand and packing four independent bytes into each word. Every actual execution has a matching assignment, including executions that read the same byte twice. Some assignments are impossible in the source, so this retry can only establish safety. It cannot provide a counterexample, verify a result or compare two versions.

The driver checks every reachable helper separately before publishing a proof. At each call the translator evaluates the arguments in order and requires the callee's precondition under the current guard. For a scalar return type, this retry can then supply a fresh value of that type. For a structured result it builds the same tree as for an arbitrary input. The caller must be safe for every possible return value.

The translator gives each input leaf its own name. Reading a record field twice uses that same name, including across the requirement and body. Only names that occur in the retained expressions consume parameters. The checker accepts at most eight distinct parameters across the requirement, body and guarantee. Each group of four independent byte reads shares a word. A fresh read while evaluating the requirement still counts immediately and blocks the retry.

The [field tests](../tests/deferred.apace) cover nested pairs, a helper returning a buffer and a record, and a guarantee that can fault only on an arbitrary prospective result. The [buffer tests](../tests/buffers.apace) check that the ninth call can still cause a fault through its requirement or its return value.

For example, [`mach_section`](../../../apps/inspect/macho.apace) checks that both headers fit in the file before calling `mach_section_fields`. This helper checks the addresses of all field reads. Only two returned words affect arithmetic safety, the section offset and the segment’s file offset. The helper checks their order before subtracting them.

When a range has no known cap or its cap is at least eight, this retry checks one arbitrary step. For a `u8` range or a `u32` literal through 64, it introduces an index of the same type and guards the step with `index < bound`. This covers the eight possible argument positions in [`input_slot`](../checker.apace) and all 16 positions in [`mach_name`](../../../apps/inspect/macho.apace) without expanding every read and branch.

The step receives an arbitrary incoming `bool`, `u8` or `u32` state. Every reachable state is among the values checked, including states produced by earlier iterations. The translator also checks `finish` with arbitrary state under the original guard, even when the loop could stop early. For example, [`decimal`](../checker.apace) must check that the next digit fits for every possible accumulator. A fixed-length array state retains its length. A pair uses a separate approximation for each component. Record fields can supply independent scalar values on demand. A merge that loses an index bound leaves the value unobserved. The safety retry leaves the loop result unobserved as well. The [negative cases](../tests/buffers.apace) include faults that depend on the preceding state at the final step and at `finish`.

For a wide `u32` range with a known difference bound the translator can keep just an upper bound on the index. Otherwise it uses an arbitrary word constrained to the range. Given `i < n` and `n <= end - offset`, adding `offset` cannot overflow and the result is below `end`. The translator checks subtraction for underflow separately. It recognizes the difference itself or an equality or upper bound in the active guard, following only positive conjunctions and matching operands by value ID. For a prefixed token, this first places the index below the token width, then below the byte array length. A different width, a disjunction or an unrecognized offset leaves the proof unresolved. See the [positive and negative cases](../tests/buffers.apace).

If the first independent-read check fails, a stricter retry can require arithmetic operations and call requirements to be safe even outside their original path guards. It preserves the checks for subtraction and array indices under their guards. This lets a later bounds check on a header offset stand on its own. The retry keeps the body of a helper that combines bits with `bor`, such as the inspector’s two-byte reader, so the caller can use its narrower range. It can also track short arrays by length. Only a successful universal check transfers.

## Checking results with independent reads

A single function with an expression guarantee can try `result_check` after full translation fails. The translator keeps the original requirement exact. It evaluates the guarantee on the actual answer and on an arbitrary prospective result, retaining operations that may fault in either evaluation. Independent array reads cover every possible array. A counterexample in this larger domain might use inconsistent reads and is discarded.

For a loop at the root of the body, the translator checks an arbitrary step and the finish expression with arbitrary incoming state. A separate boolean can select a stop answer only when the index is in range and the step stops. It can always select the finish answer. This covers every actual exit, including a zero-length range. See `result_range`, `stop_outside`, `finish_outside` and `partial_result` in the [buffer tests](../tests/buffers.apace).

## Concrete fault checks

[Concrete evaluation](concrete.draft) uses the parsed, compiler-checked source. It follows the selected branches, carries actual loop state and checks reached calls, including their requirements and guarantees. Filled arrays store one element. Updates link to the previous value, so later reads see the most recent write and the original remains available.

For a single target the driver can try boundary inputs after the normal proof paths stop. The evaluator varies scalar leaves together and individually, tries zero and maximum array elements and can vary the first element of a numeric array. For groups larger than 32 functions the graph worker supplies the selected function first and then the other definitions. The label list ends in `!` and the driver skips universal proof entirely. Individual trials still allow at most 32 active call frames and 4,096 expression visits. The worker considers up to 17 patterns and starts no further trials after exceeding 12,288 visits.

Only a true root requirement followed by a reached body fault permits a [concrete report](../structured.md#concrete-inputs). A rejected input, an unsupported expression or an exhausted budget is inconclusive. Program comparisons do not use this retry.

## Bounded byte reads

[Input construction](inputs.draft) packs eight bytes of one large byte-array parameter into two words. Its origin is the first top-level `u32` parameter, or zero when absent. That choice depends only on the input signature, so the base, draft and replay agree even when the order of reads changes. The full length is retained for `len` and bounds checks.

[Index translation](operations.draft) tracks a position plus a constant displacement by value ID. Only the origin and addition of a known nonnegative literal can produce a tracked position. Unrolled loop counters are literals. The checked addition remains in the scalar program. A dynamic read adds a bounds check under the original branch guard, including for a discarded result. Two reads at the same displacement use the same projected byte, including across calls. An unrecognized displacement or a write stops translation unless the safety check can use the length alone.

For each fixed position, distinct in-bounds displacements select distinct source bytes. Every combination of those bytes occurs in a source array. Conversely, every source array has a matching window. Positions past the end can have arbitrary projected bytes because a read there faults before using the byte. The checker never requires the whole window to fit. [Witness decoding](describe.draft) emits only the in-bounds portion.

## Process scratch storage

[memory.draft](memory.draft) addresses words within the process scratch slots. Slot 0 holds the failure flag and evaluation state at 0–7, parser state at 100–102, value and binding counters at 200–205, equality predicates at 300–324, input metadata at 400–418, window ID, length and origin ID at 420–422, safety mode at 423 and witness width at 500. Word 424 records the body check (0 outside safety bodies, 1 checking a prefix, 2 prefix complete, 3 checking the full body). Words 425–427 hold the next byte position, its group ID and the independent reads mode (0 off, 1 usual, 2 strict, 3 checking results). Word 428 is set while translating a helper body covered by its own safety check. Word 429 counts distinct retained parameters in independent checks. Words 430–437 hold their value IDs. The parameter number is eight plus the value ID, leaving positions one through eight available for ordinary inputs. Words 460–463 hold the concrete mode, fault code, pattern and scalar position. Call frames 1–32 index environment heads at 1000 + frame and function IDs at 1100 + frame.

| Slot | Contents |
|---|---|
| 1–2 | Source bytes and syntax nodes in preorder |
| 4–6 | Saved text, symbolic values and pending scalar bindings |
| 7 | Input ordinals and byte divisors at 0–8193. Word 8194 + value ID stores displacement plus one, or zero if untracked. Independent reads reserve three words at 12291 + 3 × value ID for a relation and its operands. Tags 1–5 mean conjunction, equality, less than or equal, checked difference and strict upper bound. |
| 8 | Input traversal stack |
| 9–10 | Expression stack and linked lists of local bindings |
| 11–13 | Witness fields, clause and decoding stacks, replay conditions by node |
| 14 | Stack for comparing and selecting structured values |
| 15 | Actual arguments saved while evaluating nested calls |
