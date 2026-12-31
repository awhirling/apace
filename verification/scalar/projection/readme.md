# Structured projection

[project.draft](../project.draft) and these modules form one process program. The [structured checker](../product.draft) runs it in a private directory with the compiler-checked canonical source and the selected group of functions. See [Check structured values](../readme.md#check-structured-values) for the command and supported inputs.

The parser reads record shapes from the canonical source and functions from the group. The translator allocates a tree for each input and one for an arbitrary candidate result. Scalar leaves name parameters or expressions. Value IDs start at one, leaving zero for a missing value. Trees can share subtrees, so an array update builds a fresh value.

The evaluator visits operands in source order. A stack frame holds the syntax node, call frame, guard, resume phase, two intermediate values, argument offset and a function or record ID. A zero guard means unconditional execution. Adding 4096 to a boolean value ID negates the guard. Nested guards become scalar bindings. A guarded operation gets a harmless default outside the selected path. When writing the nested `let` expressions, the translator retains every operation that can fault, even if its value goes unused.

For a refutation, replay fixes the original inputs and requires the candidate result to match the body. This recovers the full return value and, when available, the first failed conjunct. The description pass decodes the scalar witness using the same input trees.

## Process scratch storage

[memory.draft](memory.draft) addresses words within the process scratch slots. Slot 0 holds the failure flag and evaluation state at 0–7, parser state at 100–102, value and binding counters at 200–205, equality predicates at 300–324, input metadata at 400–418 and witness width at 500. Call frames 1–32 index environment heads at 1000 + frame and function IDs at 1100 + frame.

| Slot | Contents |
|---|---|
| 1–2 | Source bytes and syntax nodes in preorder |
| 4–6 | Saved text, symbolic values and pending scalar bindings |
| 7–8 | Input ordinals and byte divisors, then the input traversal stack |
| 9–10 | Expression stack and linked lists of local bindings |
| 11–13 | Witness fields, clause and decoding stacks, replay conditions by node |
| 14 | Stack for comparing and selecting structured values |
| 15 | Actual arguments saved while evaluating nested calls |
