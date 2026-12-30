# Apace 0 · Execution cases

These fixtures exercise the [execution rules](execution.md). The two complete source files below read a decimal byte and append a byte to a bounded output buffer. They are small pieces of a translator. Neither needs access to files or a heap.

## Lowering a guard

Start with [`plan_write`](graph-examples.md#planning-a-write). After resolving the local binding `step`, a compiler could use these blocks. The notation is internal. Entry assumes `sent ≤ size`.

```text
entry(size, sent, count)
    room = sub size sent
    too_large = gt count room
    branch too_large refuse() advance(size, sent, count)

refuse()
    jump end(none)

advance(s, p, n)
    value = call step(s, p, n)
    jump end(value)

end(answer)
    return answer
```

For `6, 3, 3` the call runs and the join receives `some(6)`. For `6, 3, 4` the join receives `none` and no call runs. This matters after [edit B](graph-examples.md#two-edits-against-the-same-snapshot), when the helper requires a length that fits. Evaluating both arms before selecting an answer would violate that requirement.

To test snapshot selection, start `6, 3, 4` on the version with edit A alone. Its caller always invokes the original helper. Switch the accepted head to a verified version with B alone before the call runs. The invocation must finish with the original helper and return `none`. Looking up the new helper would create the invalid combination of A and B.

At `255, 255, 1` the specification compares the exact sum 256 with 255. The body subtracts to get zero room and refuses the write. Replacing that test with `(gt (add sent count) size)` faults before the comparison. Replacing it with an addition that wraps would give the wrong answer.

## Reading a decimal byte

The tokenizer has isolated up to three bytes. Give the reader a three-byte buffer and a count of meaningful bytes. Accept exactly the ASCII decimal spellings of 0 through 255, with no leading zero except for `0` itself. Ignore unused storage. A longer token has to be handled by the tokenizer before this call.

The contract computes the number by place value. The body builds it one digit at a time with byte arithmetic. The two calculations share no parsing helper.

```lisp
(apace 0)

(fn @b5705f299e944c81bc4313f558566539
  (label read_byte)
  (export read_byte)
  (contract
    (in (bytes (array u8 3)) (length u8))
    (out (option u8))
    (require (le length 3))
    (ensure
      (if (and (gt length 0)
            (and (or (eq length 1) (gt (at bytes 0) 48))
              (all (i (range length))
                (between (at bytes i) 48 57))))
        (let a (sub (at bytes 0) 48)
          (let value
            (if (eq length 1)
              (sum a 0)
              (let b (sub (at bytes 1) 48)
                (if (eq length 2)
                  (sum (product a 10) b)
                  (sum (product a 100)
                    (sum (product b 10) (sub (at bytes 2) 48))))))
            (match result
              (none (gt value 255))
              ((some n) (eq n value)))))
        (eq result none))))
  (body
    (if (or (eq length 0)
          (and (gt length 1) (eq (at bytes 0) 48)))
      none
      (loop (acc 0) (i (range length))
        (let c (at bytes i)
          (if (between c 48 57)
            (let digit (sub c 48)
              (if (or (gt acc 25) (and (eq acc 25) (gt digit 5)))
                (stop none)
                (next (add (mul acc 10) digit))))
            (stop none)))
        (finish (some acc))))))
```

The loop header carries `i` and `acc`. At the start of an iteration, `acc` is the value of the first `i` digits and fits in a byte. A prefix below 25 can reach at most 249 with one more digit. A prefix of 25 can take a digit through 5. A larger prefix would reach at least 260. These facts justify both arithmetic operations on the `next` path.

| Meaningful bytes | Accumulator after each `next` | Exit |
|---|---|---|
| Empty | No iterations | `none` before the loop |
| `0` | 0 | Finish with `some(0)` |
| `01` | No iterations | `none` before the loop |
| `255` | 2, 25, 255 | Finish with `some(255)` |
| `256` | 2, 25 | Stop before adding 6 |
| `999` | 9, 99 | Stop before multiplying 99 |
| `1x9` | 1 | Stop at `x` without reading the last byte in the body |

For a finite reference test, enumerate all byte strings of lengths zero through three. That gives 16,843,009 distinct prefixes. Exactly 256 must succeed, once per representable value. For each prefix compare the body with the contract and with an independent list of the 256 canonical spellings. Repeat short prefixes with different padding. The range bounds and guarded constant reads explain why padding cannot matter.

### A fault an agent can reproduce

Drop the digit limit for a prefix of 25 and `256` faults in `add`. Here `draft` and `reader` are handles for that candidate snapshot and the function ID above. The path starts at the body's result expression. Each step selects a named child of the current form.

```lisp
(fault overflow
  (snapshot draft)
  (calls reader)
  (input (bytes 50 53 54) (length 3))
  (part body)
  (path else step body then body else value)
  (iteration 2)
  (operation add u8 250 6))
```

The multiplication succeeded. The agent can repair the preceding guard and replay the same input. Dropping the leading-zero test instead makes `01` return `some(1)`, violating the postcondition with no arithmetic fault. Both failures go back to the author under the [same task](changes.md#decisions-an-agent-can-act-on).

## Appending an output byte

An emitter receives storage, the length already used and the byte to append. A full buffer returns `none`. Success returns the new storage and length. The contract describes every resulting position independently of `put`.

```lisp
(apace 0)

(fn @ced42b94e86d47c18dd0940b64aa2813
  (label append_byte)
  (export append_byte)
  (contract
    (in (storage (array u8 3)) (used u8) (byte u8))
    (out (option (pair (array u8 3) u8)))
    (require (le used 3))
    (ensure
      (match result
        (none (eq used 3))
        ((some output)
          (and (gt 3 used)
            (and (eq (second output) (add used 1))
              (all (i (range 3))
                (eq (at (first output) i)
                  (if (eq i used) byte (at storage i))))))))))
  (body
    (if (eq used 3)
      none
      (some (pair (put storage used byte) (add used 1))))))
```

Start with `[10, 20, 30]`, `used = 1` and `byte = 99`. The successful result contains `[10, 99, 30]` and length 2. Reading the original storage at index 1 must still give 20. The [region implementation](memory-examples.md#reusing-an-output-buffer) must preserve this observation even when it reuses storage.

At `used = 3` the body must skip `put`. At `used = 4` the entry is outside the domain. A caller that passes 4 has a fault even if it immediately discards the answer.

## Conformance cases

Check these fragments with no outer type expectation unless indicated. Run successful cases both before and after optimization. Use the diagnostic evaluator for faults. Test invalid programs before code generation.

| Expression or situation | Required observation |
|---|---|
| `(if true 7 (add 255 1))` | Return 7. The unselected arm is well typed. |
| `(if true 7 false)` | Reject the type mismatch even though the condition is constant. |
| `(let unused (sub 0 1) 7)` | Fault at the subtraction before entering the body. |
| `(pair (add 255 1) (sub 0 1))` | Report the left operand's overflow first. |
| `(and false (eq (sub 0 1) 0))` | Return false. |
| `(match (some 0) (none (sub 0 1)) ((some x) x))` | Return 0 without evaluating the absent arm. |
| `(fold (v 5) (i (range 0)) (add v 255))` | Return 5 without an update. |
| `(fold (p (pair 1 2)) (i (range 1)) (pair (second p) (first p)))` | Return `(2, 1)`. Both projections see the old state. |
| `(loop (v 7) (i (range 2)) (stop v) (finish (sub 0 1)))` | Return 7 without evaluating `finish`. |
| `(at (fill u8 0 1) 0)` | Fault on the first index of an empty array. |
| `(add (u32 255) 1)` | The general compiler infers `u32` and returns 256. The [seed profile](types.md#bootstrap-boundary) requires `(u32 1)`. |
| `(add (u32 255) (u8 1))` | Reject the mixed widths. |
| `(add (u32 4294967295) (u32 1))` | Fault on wide addition. |
| `(all (i (range 2)) (gt (sub 0 i) 0))` in a contract | The first item is false. The second faults, making the predicate undefined. |
| A `u8` body returns 0 and promises `(or (eq result 0) (gt (add result 1) 0))` | The invocation passes. Reject the contract because evaluating it at result 255 faults. |
| The checker stops after a sample of the array inputs | Report `unknown` for any universal claim that still lacks sufficient evidence. |

For the first native backend, also run [the write planner](graph-examples.md#two-edits-against-the-same-snapshot) on every admitted input. Check the [ID reader](graph-examples.md#reading-apaces-own-ids) with all 256 byte values at each position in an otherwise valid array. Those position tests exercise the loop. The separate argument that its accumulator means “every byte so far was valid” covers combinations of invalid bytes.
