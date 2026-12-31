# APB 1 · Rebuilding the writer

The [reference build](service-build.md) starts with the [canonical source](fixtures/service-build/writer.apace) and two selected roots. It must reproduce the [plan](fixtures/service-build/writer.plan), all 331 bytes of the [original image](fixtures/service/writer.apx.hex) and the complete [build record](fixtures/service-build/writer.apb).

After [building the tools](fixtures/readme.md), run this from the repository root.

```sh
.build/fixture-service-build
```

The [fixture checker](fixtures/service-build/check.draft) validates the source forms and expands the [instruction templates](fixtures/service-build/x86_64.txt) into bytes in memory. It never loads the resulting program. The source uses proposed effects and commit forms outside compiler C's current language.

## Following the request

Select `flush_reply` as turn and `commit_reply` as commit, using their full IDs in the recipe. The [turn and resume](effect-examples.md#sending-a-partial-reply) and [commit](concurrency-examples.md#a-writer-with-two-inbox-places) definitions appear in increasing ID order in the source, so the private resume comes first. The host calls them in a different order.

```text
(plan suffix 0 (prefix 6))
(slot 0 write 0 6)
(site 0 0 6 2)
(entry 0 @be1846a3ca87418fb34ed07cef5ed514 suffix 0)
(entry 1 @8a8c2c5849bd4b688d9cd2aa03a8c697 commit)
(entry 2 @70a3d476cf704d909f3546336d13a7cb advance)
```

1. Source byte 1405 opens `(tx (write 6))`. Slot 0 becomes the row at image byte 40. At source byte 1773 the turn asks to write the suffix through `tx`. This is the only issue occurrence, hence site 0.
2. Source byte 1820 opens `(resume advance sent)`. Resolve `advance` through `use` at 1679. It names the private definition ending in `a7cb`. The saved value is the old cursor. Site 0 binds to resume row 2.
3. Image byte 48 starts the site row. It contains slot 0 and ceiling 6. The turn returns the issue at file byte 187. Its site word remains zero from frame initialization. A host reading that word selects row 2 at file byte 112. The row points to text offset 160, file byte 300.
4. At cursor 3 on `ok=12\n`, this path must request `12\n`. A reply accepting one byte gives the resume `[3, 1, 1]`. It returns `[4, 1]`. Commit receives `[3, 4, 1]` and returns cursor 4 with `again`. The [next turn](host-examples.md#one-deployed-writer) must offer `2\n`.

The record preserves the join between these coordinates.

```text
(slot 0 1405 40)
(issue 0 1773 1820 48 187)
(phase 0 56 150 192 32 8)
(phase 1 84 192 300 20 8)
(phase 2 112 300 331 20 8)
```

The turn needs eight message bytes including padding, four cursor bytes and twenty output bytes. Commit and resume each need three input words and two output words. All are leaves. The host can reuse 32 workspace bytes and eight stack bytes serially. The [pending request, answer and inbox](service-image.md#reserving-a-service) have separate lifetimes.

## Following a guard

```text
(retain 2 158 67 306 315)
(omit 2 212 resume_result)
(omit 2 328 checked_sum)
```

The resume requires the **mathematical** sum of saved cursor and progress to be at most six. Its source requirement starts at byte 158. At file byte 303 the machine adds the two words. Follow the two failure branches to the first trap at file byte 140.

| File byte | Instruction bytes | Condition | Destination |
|---:|---|---|---|
| 306 | `0f 82 54 ff ff ff` | Carry out of the word | `312 − 172 = 140` |
| 315 | `0f 87 4b ff ff ff` | Low word above six | `321 − 181 = 140` |

For a direct test of the pure requirement, try saved cursor 4,294,967,295 with progress 1. The low word is zero. Only the first branch catches the violation. Saved cursor 5 with progress 2 needs the second branch. Neither is a valid answer for this writer at dispatch. These tests distinguish checking the pure entry from checking the host's actual offer.

On success the same computed sum can serve the body addition at source byte 328. The independent argument for omitting its overflow check depends on both guards preceding use of that value. If the report mentions only byte 315, reject the incomplete report even when the machine code is intact.

## Reproduction cases

The original recipe is 251 bytes including LF. Its digest is `hc4cedd6539b73ed3ec89db032858af30a88f8a3f85407baa46cbc1ac7054d613`. The complete APB is 834 bytes with digest `hc8173fdd3c51d30dc3192a54c4edbd6f004ab7bcec2fff52feadfa01ab8f92a6`. The products line gives the identities of the 217-byte plan and raw image. The first line names the 1,846-byte source.

| Independent change | Required observation |
|---|---|
| Rename only the turn label to `flush_output` | New recipe and shifted source positions. Identical plan and image. |
| Raise `tx` to eight | The slot changes in the plan. The site ceiling remains six. Only image byte 44 changes. A six-byte grant fails. |
| Put `(audit (write 12))` before `tx` | Site 0 now uses slot 1. The site row starts at 56 and the turn at 158. All 191 text bytes stay identical. |
| Change the private resume ID and its binding together | Update the plan and resume directory ID. Changing only the binding leaves a missing definition. |
| Increase the width from eight to nine | The turn workspace grows from 32 to 36 bytes. Commit and resume stay at 20. |
| Claim a 36-byte workspace for the six-byte writer in the report | The report disagrees with the recomputed layout even though the space would suffice. |
| Change the saved cursor to zero or complete an unfinished head | Outside the supported source forms. Never emit the old template for the changed body. |

### Redirecting a request

Start with the two-slot variant. Both slots can accept six bytes. Change the slot position at file byte 56 from 1 to 0 and update the image digest in the APB. A shape check still passes. Rebuilding first disagrees at the image. Now change the plan's site row to `(site 0 0 6 2)` and update the plan digest too. The plan, image and record now agree with one another. Rebuilding from source first disagrees at the plan. The source still names `tx`.

The checker runs both cases and the comparisons above. Run the [service reader](fixtures/service/check.draft) and [host model](fixtures/host/check.draft) separately to check their respective boundaries.

During design, a separate x86-64 emulator exercised the generated images for all 104 widths. For each width use one message with successive byte values, every cursor, every legal positive advance and the three zero-progress answers. This covered 5,460 requests, 209,300 completions and 104 silent finishes. These temporary tests supply examples of behavior. A [native service claim](service-build.md#independent-checking) still needs an argument covering all inputs and allowed machine states.
