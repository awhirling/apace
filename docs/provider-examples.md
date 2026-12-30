# Apace 0 · A stream with three places

The [provider model](providers.md) asks what the stream actually accepted. Here the stream is small enough to inspect after every action. The [queue](fixtures/provider/queue.apace) and the [writer host](fixtures/host/writer.apace) execute independently.

## Choose the boundary

Take the [two-line deployment](service-release-examples.md#bind-the-use) and issue a new model use. Select this queue as the client's local reply stream. The service still offers up to six bytes, the host still allows twelve confirmed bytes and only the peer may drain the queue. Assume a running serial model with private storage and a single authenticated writer channel. There is no delivery deadline.

Pin this revision B source after canonicalization. The entry is the test exchange. Neither the writer nor a peer can supply queue state in a deployment.

```text
entry    @9eb25f149e912865f11bd4d2933160a4
source   3064 hf290011c6fc5c5295ed504599b32d2ddd71fdc4aa717da39dc2bfa85275d9bf7
```

Acceptance occurs when the provider publishes the updated queue. It copies at most three bytes and releases the offer. The adapter normally forwards the [`progress_0` report](foreign-examples.md#settling-a-foreign-write) inline. One test delays that notification. The queue's seven bytes of logical state, the adapter and test exchanges are outside the writer's 92-byte value budget. A native deployment must account for physical storage, code, synchronization and lifetimes separately.

## One step

The test harness passes seven state bytes, one ASCII command and any offer. A successful step returns seven state bytes followed by any answer. The first four bytes are the head index, occupied count, closed flag and watch state. The last three are physical cells. Start with all zeros. Unoccupied cells can retain arbitrary values.

| Command | Action |
|---|---|
| `W` followed by 1–6 bytes | Require no watch. If closed, return `02`. Otherwise if full, set the watch to due and return `01`. Otherwise append as much as fits and return `00` followed by the accepted count as a little-endian `u32`. |
| `D` | If occupied, remove and return the oldest byte, even after close. An empty queue returns no byte. |
| `C` | Close the writing end. Preserve all unread bytes. |
| `A` | Arm a due watch and immediately check for space or closure. |
| `N` | Consume a latched observation and clear the watch. |

The watch is absent (0), due after blocking (1), armed (2) or latched (3). An armed watch latches on space or closure. If the change happened while the watch was due, `A` sees the new condition. A latched watch survives further drains. Only `N` enables another offer. The host checks the watch identity and still requires commit and current rights. Malformed state or commands fail the exchange without producing a stream answer.

## Check both histories

Read the occupied cells in order starting at the head and wrapping at three. Call this sequence `Q`, and the bytes already drained `D`. The [actual acceptance history](providers.md#establishing-the-stream-claim) is `D ++ Q`. It starts empty.

For an open nonfull queue with `n` occupied cells and offer `B`, take `p = min(length(B), 3 − n)`. The copy writes positions `(head + n + i) mod 3` for `0 ≤ i < p`. Because `n + p ≤ 3`, each position is distinct and outside the occupied prefix. The stored byte is exactly `B[i]`. The new queue is `Q ++ B[0:p]` and the report carries the same `p`. No branch depends on payload bytes.

A drain moves the first byte of `Q` to the end of `D`, preserving their concatenation. Blocking, closing, reporting closure, arming and consuming readiness leave it unchanged. Changing owners preserves the queue and the peer. These steps give the induction for the serial model under the stated assumptions.

### Drain before the report

Offer `ok=12\n` and hold back the first notification. Let the peer read `o`. The queue now contains `k=`, so the stream has accepted `ok=`. The host still has zero confirmed bytes, cursor zero and six bytes held. A timeout followed by a request to transfer changes none of those facts.

Deliver the original notification. The host now charges three and releases the remaining hold. The cursor stays at zero until commit. Only then can owner 2 take over at three. Resubmitting the first offer on timeout would have duplicated bytes the peer could already see.

### Transfer a blocked writer

| Event | Drained | Queue in order | Host after commit or transfer |
|---|---|---|---|
| Offer `ok=12\n` | Empty | `ok=` | Owner 1, cursor 3, three spent |
| Offer `12\n`, block, arm, commit and transfer | Empty | `ok=` | Owner 2, cursor 3, parked |
| Drain one, consume readiness and offer `12\n` | `o` | `k=1` | Cursor 4, four spent |
| Offer `2\n`, block, drain three before arming | `ok=1` | Empty | Recheck sees space. The wake survives commit. |
| Offer `2\n` | `ok=1` | `2\n` | First head complete, six spent |
| Offer `ok=13\n` | `ok=1` | `2\no` | Second head at cursor 1, seven spent |

Finish the second line and drain. Require `ok=12\nok=13\n` in order. In another run close the full queue while a watch is armed. The wake allows one attempt that reports `closed`. Preserve cursor three, the failed head and the readable `ok=`.

### Keep the report and change one byte

```text
offer                  6f 6b 3d 31 32 0a
completion             00 03 00 00 00
expected occupied      6f 6b 3d
faulty occupied        6f 6b 21
```

The count passes in both cases. At offset two the independent observation refutes the faulty provider's claim. Keep this witness with the affected selection. A real stream whose contents the host cannot inspect needs other evidence or a permitted trust premise about acceptance.

## Decide whether to bind

Assume the other [service release checks](service-releases.md#qualifying-the-writer) hold. Change one condition at a time.

| Observation | Decision |
|---|---|
| The checked queue accepts six-byte offers and publishes up to three bytes at a time. | The model use can qualify. Short writes are permitted. |
| The selected adapter rejects any offer larger than three. | Reject the use. The very first six-byte request is a witness. |
| The adapter can keep reading the caller's range after the callback. | Reject this selection under the required release rule. |
| The operator selects a native stream with only the queue model as evidence. | The use is incomplete. The actual provider's behavior remains unknown. |
| Two authorized routes resolve through different handles to the very same queue. | Admit at most one exclusive writer. A second claim must fail even if both uses qualify independently. |
| The stream is replaced between preparation and admission, reusing the same handle number. | Refuse the stale preparation. Check the new lifetime and client destination before binding. |

In the last two cases the service release and the reusable provider argument can remain valid. The host has learned something about this attempted binding.

## Run the cases

With [apace-author built](../apps/author/readme.md#build), run the [checks](fixtures/provider/check.sh) from the repository root.

```sh
sh docs/fixtures/provider/check.sh
```

The [reference calculation](fixtures/provider/cases.awk) rotates the cells into a flat sequence. It compares all 72 valid control states with six offer lengths and four other commands. Of the 720 cases, 333 succeed and 387 must refuse the step. Nine distinct markers distinguish the six input positions from the three old cells. Ten more inputs exercise invalid states and framing. The [APV 2 proof](provider-evidence-examples.md) covers every byte value and shows how an edited provider could pass all 720 marker cases while corrupting a reply.

The combined replay uses the writer's pending head and hold to choose the suffix. It feeds the queue's actual reports and wakeups into the host and compares the two histories after each event. It includes stale signals, both orders of arming and draining, closure before commit and the altered-byte witness. These are executable model checks. They do not validate a native callback path, prove the local compiler correct or authorize a live binding.
