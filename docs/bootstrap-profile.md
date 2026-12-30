# Apace 0 · Bootstrap source profile

Proposed revision 0 of the [translator subset](bootstrap.md#the-translator-subset). Both parts of `T` are written in this subset. The planner reads it and the expander reads the resulting [plan](bootstrap-plan.md). A person can produce the entire input with a text editor. The [target rules](bootstrap-target.md) specify the bytes to emit.

## Bytes and grammar

Accept one [canonical stream](graph.md#text-in-git). Use ASCII throughout. An atom is a single token. Write exactly one space between consecutive children of a list, including between adjacent lists. No spaces follow `(` or precede `)`. Each top-level record ends in one LF, including the last. No other whitespace, comments, encoding markers or trailing data are permitted.

In the grammar, lowercase atoms and parentheses are literal. Capitalized names are productions. A vertical bar separates alternatives. Braces mean zero or more repetitions. `LF` is byte 10. Layout in the grammar itself is for reading.

```text
File     = (apace 0) LF Function LF { Function LF }
Function = (fn Id (label Name) Export Contract Body)
Export   = (export) | (export run)
Contract = (contract (in { Parameter }) (out Type) (require Expr) (ensure Expr))
Parameter = (Name Type)
Body     = (body { Use } Expr)
Use      = (use Name Id)

Type     = bool | Word | (array Word Nat) | (pair Type Type)
Word     = u8 | u32

Expr     = Name | result | true | false | Byte | (u32 Nat)
         | (let Name Expr Expr) | (if Expr Expr Expr) | (call Name { Expr })
         | (not Expr) | (Binary Expr Expr)
         | (pair Expr Expr) | (first Expr) | (second Expr)
         | (fill Word Nat Expr) | (at Expr Expr) | (put Expr Expr Expr)
         | (loop (Name Expr) (Name (range Expr)) Step (finish Expr))
Binary   = and | or | add | sub | mul | eq | le | gt
Step     = (next Expr) | (stop Expr) | (if Expr Step Step) | (let Name Expr Step)
```

- `Id` is `@` followed by exactly 32 lowercase hexadecimal digits. Compare digit strings bytewise.
- `Nat` is `0` or a nonzero decimal digit followed by zero or more decimal digits. Limit the value to 4,294,967,295. `Byte` uses the same spelling with a maximum of 255. Check the [prefix before each multiplication](compiler-examples.md#writing-a-word).
- `Name` matches `[a-z_][a-z0-9_]*`. Reserve all literal names in the grammar, including `u8` and `u32`, except `run`, which is special only in `Export`. Also reserve `option none some match par fold ge between sum product all buffer view region len load store borrow split join unpack same effects quiet requested reply issue resume done forward`. Match whole tokens. A label is descriptive and binds nothing.

## Resolution

Require strictly increasing function IDs and exactly one `(export run)`. Its input types, in order, are `(array u8 N)` and `u32`. Its output is `(pair u8 (pair (array u8 M) u32))`. Both lengths are constants and may be zero. Parameter spellings are local. All other functions are private.

Each `use` binds a local call name to a definition with a smaller ID. Check even unused bindings. Only `call` can use this name, with arguments in the declared order. A reference to a missing ID is invalid. A reference to an existing later definition exceeds the profile. To distinguish them, a reader can index the headers first or finish scanning on failure. Reject cycles, including a self-call. No valid boot invocation can call back into `run`.

Parameters are visible in the two predicates and body. Call names are visible in the body expression. `result` is visible only in `ensure`. A `let` introduces a value only for its last child. Bind loop state in the step and finish, and the item only in the step. Neither loop name is in scope in the initializer or bound. Reject duplicate names in one scope and shadowing of active bindings. Disjoint scopes may reuse spellings. Reject any free name.

## Types and execution

Apply the [execution semantics](execution.md) with exact structural type equality. Check all definitions, including both arms of every branch. Each function has one declared result type. Both predicates must be boolean and contain no `call` or `loop` at any nesting depth. Check `require` before the body and `ensure` on its result with the original inputs available. These runtime checks cover the invocation only.

| Form | Constraint and result |
|---|---|
| `let`, `call` | Infer the binding type from its expression. A call needs the exact arity and input types and yields the declared output type. |
| `if`, `and`, `or`, `not` | Conditions and logical operands are boolean. The two value arms have the same type. Use the selected arm and short-circuit logical operations. |
| `add`, `sub`, `mul` | Two like unsigned words yield that width. Fault on overflow or underflow. |
| `eq`, `le`, `gt` | Like unsigned words yield a boolean. `eq` also accepts two booleans. |
| `pair`, `first`, `second` | Construct the ordered type from both operands. Evaluate the whole pair before projecting a component. |
| `fill` | The initializer has the specified word type. Evaluate it once even at length zero. |
| `at`, `put` | Require an array, either width of unsigned index and, for `put`, the exact element type. Evaluate all operands left to right before testing the index. Yield the selected element or the updated array. |
| `loop` | Evaluate the initial state and then the unsigned bound once. The cursor has the bound's type. The finish expression sets the loop's result type. |
| Step | Every path ends in `next` of the invariant state type or `stop` of the finish type. A stop skips finish. A nested loop has its own transfers. |

For a step `if` the condition must be boolean. Neither arm supplies a value to the other. All components of a `next` see the same old state. Range iteration starts at zero and ends before the bound. Advancing from the last item to the bound is representable even at the maximum unsigned value.

## Limits and diagnostics

Start reconstruction experiments with these **provisional capacities**. They are inputs to the translator build. Record their actual values with each seed revision. The [two-byte test](compiler-examples.md#a-program-small-enough-for-the-seed) has its own `N` and `M`. The limits below describe the whole translation. Use the [plan capacities](bootstrap-plan.md#capacity) for each component's actual `run` arrays.

| What is counted | Inclusive maximum |
|---|---|
| Canonical source bytes `N` for `T` | 1,048,576 |
| Complete image bytes `M` for `T` | 16,777,216 |
| Definitions, including `run` | 1,024 |
| Simultaneously open lists, counting the outer record | 256 |
| Parameters per function, `use` entries per body | 64 parameters and 256 entries |
| Identifier bytes excluding delimiters | 128 |
| Writable image storage, including temporaries | 268,435,456 bytes |

Use source spans for names. Use flat tables indexed by bounded integers and an explicit work stack for nested forms. Bound the number of expression records by source bytes. Inspect the complete stream before publishing any output. Reading an array type needs only its element type and length. Check the size of each pair, array, slot range and code reservation before advancing a cursor. An exceeded capacity is a tool limitation.

On success the planner returns status 0 with the complete plan prefix and the expander returns status 0 with the complete image prefix. On a source translation failure the planner returns status 1 and a nine-byte diagnostic. Byte zero is a category. Bytes 1 through 4 give the zero-based offset in the input. Bytes 5 through 8 give a detail word. Both words are unsigned and least significant byte first. Use the offending token's start, the first bad separator or the input length for a missing suffix. Use the enclosing form's opening parenthesis for a layout failure.

| Category | Meaning | Detail |
|---|---|---|
| 1 | Malformed record, spelling or literal | 0 |
| 2 | Invalid binding, type or entry signature | 0 |
| 3 | Recognized Apace feature outside the profile, including forward order | 0 |
| 4 | Capacity exhausted | Limit number below |

Use detail 1 for source bytes, 2 for image bytes, 3 for definitions, 4 for nesting, 5 for parameters, 6 for uses, 7 for name bytes and 8 for writable storage. Excess host input can be refused before `T` runs. Check lexical structure and record shape, then declarations and bindings, then types, then target layout. Within a pass visit records and children in source order. Report the first failure encountered. Category 3 says only that the requested feature is unavailable. The general compiler must still validate the whole program.

Keep this diagnostic distinct from a [process exit](bootstrap-target.md#entry-adapter). A successful compiler run produces no claim of universal correctness or permission to publish.
