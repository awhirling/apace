# APV 1 · Checking the writer

Replay the [service claim](service-evidence.md) for the [canonical writer](fixtures/service-build/writer.apace) and the [331-byte image](fixtures/service/writer.apx.hex). Select the turn and commit by the IDs of `flush_reply` and `commit_reply` and request `prefix_x86_64 0`. The [evidence file](fixtures/service-evidence/writer.apv) is 1,300 bytes. Its nine paths cover 40 completed cases.

After [building the tools](fixtures/readme.md), run this from the repository root.

```sh
.build/fixture-service-evidence
```

The [fixture checker](fixtures/service-evidence/check.draft) verifies the fixed source digest and uses the equations below for those exact definitions. It reads the directory, decodes the supported x86-64 instructions as data and compares each attempted path with the actual successors, output words and storage use. It reads neither the APB nor the emission templates.

This is a small independent replay for one source and layout. It cannot check arbitrary Apace source. It declines paths that read message bytes, require unspecified registers or use instructions outside its small model. Its diagnostics distinguish unsupported replay, an invalid file, a mismatched subject and an open claim. It runs no guest code and contacts no stream.

## Why forty cases suffice

Keep all six message positions arbitrary. The [source](effect-examples.md#sending-a-partial-reply) selects a range without inspecting any byte. In the native turn the only input read is the cursor at offset 8. The host resolves the returned range against the same immutable message. The later calls have no message input. Thus one argument per cursor and answer covers all `256⁶` messages. A new branch on a byte would need a new argument.

For `s < 6`, subtraction gives `1 ≤ 6 − s ≤ 6`. There are `6 − s` possible positive advances, plus blocked, closed and denied. Across the six cursors that gives 21 advances and 18 zero-progress answers. Include one silent case at six. The checker examines seven turns, 39 resumes and 40 commits. Count **40 complete interactions**, not 86 independent choices of input.

For each answer, `s + p ≤ 6` establishes the resume requirement. The saved cursor and the actual progress determine the sum. The status comes directly from the answer. The [commit relation](concurrency-examples.md#a-writer-with-two-inbox-places) therefore admits the result. The only complete outcomes are the six advances reaching the end and the silent finish. Fifteen advances retain the head. Six blocked answers retain it with a readiness obligation. The twelve closed or denied answers preserve the cursor and stop.

## A short write across the wait

Use `ok=12\n` and cursor 3 for illustration. Read these three rows from the evidence file. All successor numbers are text offsets.

```text
(evidence 0 (for (turn issue)) (by (path 0 (next 22 24 host) (words 1 0 s left s) (workspace 32) (stack 8))))
(evidence 0 (for (resume 0)) (by (path 0 (next 172 181 host) (words r status) (workspace 20) (stack 8))))
(evidence 0 (for (commit partial)) (by (path 0 (next 70 75 84 136 144 149 host) (words r 1) (workspace 20) (stack 8))))
```

1. **Turn.** Start at 10. The cursor passes the guard and differs from six. Both jumps fall through. The output is `[1, 0, 3, 3, 3]`. Resolve site 0 to slot 0 and resume row 2. Compare the offered bytes `31 32 0a` before giving the program any answer. Hold this request, the saved 3 and the original code. Discard the frame.
2. **Resume.** Suppose the stream accepts two bytes. The host records progress 2 while the committed cursor remains 3. Enter at 160 with `[3, 1, 2]`. Neither the carry guard nor the comparison with six fails. The returned words `[5, 1]` mean cursor 5 and advanced.
3. **Commit.** Enter at 52 with `[3, 5, 1]`. Advanced takes the branch to 136. The increased cursor passes the guard. At 147 the equality branch falls through to 149. The returned words `[5, 1]` now mean cursor 5 and again. The next offer contains only the newline.

Progress 3 instead gives the final path. At 147 the branch goes to 159. The output stays zero from initialization. The largest workspace access ends at 12 even though the frame requires 20 bytes. Only the actual path can justify this observation. All calls include the host return in their eight stack bytes.

## Three first disagreements

The checker makes each edit in a private copy, checks that the old subject no longer matches and selects the edited image for the corresponding witness. Use the same message and cursor 3 throughout. These offsets are **file bytes**.

| Edit and evidence | Replay finding |
|---|---|
| [Short offer](fixtures/service-evidence/short.apv), byte 175 from `06` to `05` | Turn subtracts 3 from 5. It returns `[1, 0, 3, 2, 3]`. The range fits but offers `12` instead of `12\n`. Stop before supplying a reply. |
| [Wrong status](fixtures/service-evidence/status.apv), byte 326 from `04` to `08` | The correct request advances by two. Resume loads progress in place of status and returns `[5, 2]`. Reject it before commit. Preserve the two confirmed bytes for reconciliation. |
| [Kept head](fixtures/service-evidence/complete.apv), byte 288 from `0a` to `00` | The correct request advances by three. Resume returns `[6, 1]`. The commit branch now reaches 149 and returns `[6, 1]` instead of `[0, 0]`. The host must withhold publication. |

For the wrong-status image try progress 1. The two fields happen to be equal, so this input cannot refute the claim. Try progress 4. The stream was offered three bytes, so the trace cannot reach resume under this model. Neither attempt can establish the claim either.

## Incomplete evidence

| Change to the proof | Result with no other search |
|---|---|
| Remove the denied row | 34 of 40. The closed row cannot cover the six missing denials. |
| Repeat that incomplete file | Still 34. A second matching file supplying the denied row closes the gap. |
| On the issue path replace successor 24 with 48 | Only the silent case closes. The evidence cannot steer the branch. |
| Use literal 1 instead of `status` for resume | The path fails for zero-progress replies. The one proposed group loses coverage as a whole. |
| Claim 12 workspace bytes on partial commit | That path writes through byte 19. All fifteen partial cases remain open. |
| Duplicate the denied row within one file | Malformed file. Discard it. |

### A missing guard that all forty cases miss

In another copy, zero file bytes 308 through 311. The carry branch at 306 now falls through even on carry. Select the new subject and replay the same path arguments under its new digest. All 40 legal interactions still pass. A valid reply cannot overflow this sum.

Now call the pure resume in an isolated model with saved cursor 4,294,967,295 and progress 1. The mathematical sum is 4,294,967,296. The original traps at 67. The changed code returns `[0, 1]`. This refutes the broader claim about enforcement of the [entry requirement](service-build-examples.md#following-a-guard). That cursor lies outside the interaction domain.

The fixture checker tests the positive paths and changed subjects. During design a separate x86-64 emulator also confirmed the path records, the three mismatches and both outcomes of the out-of-domain call. A full release still needs the build, source, host and policy checks appropriate to its use.
