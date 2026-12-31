# APX 1 · The writer image

Design fixture for the [service image format](service-image.md). Decode the hex pairs in [writer.apx.hex](fixtures/service/writer.apx.hex), ignoring whitespace. The 331 resulting bytes describe the writer from the [host cases](host-examples.md#one-deployed-writer). The x86-64 bodies were assembled by hand for the experiment. The [APB 1 reference build](service-build-examples.md) reproduces those bytes from the source forms. The [APV 1 cases](service-evidence-examples.md) check the interaction. This fixture has no signed build.

**Change file byte 44 from `06` to `08`.** The writer now requests an eight-byte slot. The message is still six bytes, the single site still offers at most six and every instruction is unchanged. The [inspector walkthrough](../apps/inspect/readme.md#what-changes-if-the-writer-asks-for-more) shows the wider declaration before the candidate runs. A host with a six-byte grant should decline the candidate before disturbing the old writer.

## Reading the image

```text
APX 1   x86-64   service/0   prefix/0
message 6 bytes   state u32 accepted prefix
slot 0   write/0   up to 6 bytes per request
site 0   slot 0    up to 6 bytes from the head   saved u32   resume row 2

turn     @be1846a3ca87418fb34ed07cef5ed514   text+10    workspace 32   stack 8
commit   @8a8c2c5849bd4b688d9cd2aa03a8c697   text+52    workspace 20   stack 8
resume   @70a3d476cf704d909f3546336d13a7cb   text+160   workspace 20   stack 8
```

Here `N = 6`, `L = J = 1`, `P = 8` and `C = 191`. The 40-byte header, two eight-byte rows and three 28-byte entries put text at file offset 140. The whole original file has [digest](packages.md#what-identifies-the-bytes) `a0bb00ff3ce6a8feb8f1f382d8c2d172c08ac587c4d7e27d0131e7dc21636c34`. Hash the decoded bytes.

| File interval | Text interval | Contents |
|---|---|---|
| `[0, 40)` | — | Header |
| `[40, 48)` | — | Protocol 1, slot limit 6 |
| `[48, 56)` | — | Slot 0, site limit 6 |
| `[56, 140)` | — | Turn, commit and resume rows at 56, 84 and 112 |
| `[140, 150)` | `[0, 10)` | Five designated traps |
| `[150, 192)` | `[10, 52)` | Turn, 13 instructions |
| `[192, 300)` | `[52, 160)` | Commit, 31 instructions |
| `[300, 331)` | `[160, 191)` | Resume, 9 instructions |

Use the [turn and resume](effect-examples.md#sending-a-partial-reply) and [commit](concurrency-examples.md#a-writer-with-two-inbox-places) contracts as the reference. In each body the output starts at workspace offset 12. All three rely on the fresh zero fill. None makes a nested call.

- **Turn** reads the cursor at 8. Above six, branch to trap 67. At six, store six at 16 and return the silent result. Otherwise store the issue tag at 12, cursor at 20 and 28, and six minus cursor at 24. The zero at 16 selects site 0. The instructions never need to read the line. The host selects the bytes.
- **Commit** checks the old cursor, result cursor and status together. An impossible combination branches to trap 67. Leave both output words zero for completion. For an incomplete line copy the cursor to 12 and put `again` or `fail` at 16.
- **Resume** adds progress at 8 to the saved cursor at 0, trapping at 67 on carry or a sum above six. Store that sum at 12 and copy the status from 4 to 16. Only the host knows whether this progress was possible for the actual submission.

## Following three accepted bytes

Give the turn a fresh 32-byte workspace. Put `6f 6b 3d 31 32 0a 00 00` at offset zero for the first head, `ok=12\n`, with padding. The cursor at 8 is initially zero. Read the following rows in time order. Each call has a fresh frame. Numbers in brackets are consecutive little-endian words.

| Call | Input | Output at 12 | Meaning |
|---|---|---|---|
| Turn | Head, 0 | `[1, 0, 0, 6, 0]` | Site 0 offers all six bytes and saves 0. |
| Resume | `[0, 1, 3]` | `[3, 1]` | The stream accepted `ok=`. |
| Commit | `[0, 3, 1]` | `[3, 1]` | Keep this head at cursor 3. Transfer can now proceed if paused. |
| Turn under the new owner | Same head, 3 | `[1, 0, 3, 3, 3]` | Offer `12\n` only. |
| Resume | `[3, 2, 0]` | `[3, 2]` | Blocked. |
| Commit | `[3, 3, 2]` | `[3, 1]` | Keep the head and wait for fresh readiness. |
| Turn after readiness | Same head, 3 | `[1, 0, 3, 3, 3]` | Offer the same three bytes. |
| Resume | `[3, 1, 3]` | `[6, 1]` | The last three bytes were accepted. |
| Commit | `[3, 6, 1]` | `[0, 0]` | Release the head and start the next at zero. |

The two `[3, 1]` outputs of the first resume and commit have different types. The first means three accepted and `advanced`. The second means cursor three and `again`. Transferring between those calls would let the new writer resend `ok=` from the old cursor at zero.

For the [two-place deployment](host-examples.md#the-point-where-replacement-becomes-safe), plan for 16 payload bytes and four state bytes. Separately reserve 16 request bytes, eight reply bytes, eight result bytes, a reusable 32-byte workspace and eight stack bytes. The stream borrows the pinned head. These sizes exclude code, host records, provider overhead and overlap between generations. The twelve-byte quota counts confirmed progress independently of storage.

## Cases for a reader and host

Check edits first against the original identity. Every edit fails that check. For the independent tests below, inspect each edited file under its own identity. Leave the edited code inert.

| Edit or event | Expected decision |
|---|---|
| Byte 44 becomes `08` | Well formed. Fails the six-byte binding and no longer matches the original source declaration. |
| Byte 44 becomes `05` | Malformed. The site still permits six. |
| Byte 48 becomes `01` | Malformed. There is no slot 1. |
| Byte 76 becomes `1c` | Malformed. A 28-byte turn frame has no room for the saved word at 28. |
| Byte 100 becomes `35` | Layout passes. Commit would start at text offset 53, inside the three-byte load at 52. Reject during instruction checking. |
| Byte 56 becomes `00` | Layout passes. Turn ID no longer matches the expected definition. |
| At cursor 3 turn returns `[1, 0, 3, 1, 3]` | The range fits. The source requires all three bytes. Reject the [changed request](effect-examples.md#changing-the-write-size) during behavior checking. |
| Report four accepted for the three offered | Quarantine before resume. The slot ceiling cannot validate this answer. |
| Start independently at cursor 6 | Turn returns `[0, 6, 0, 0, 0]`. Skip resume. Commit returns `[0, 0]`. |
| Start independently at cursor 7 | The turn's guard branches to text offset zero, reporting `outside_domain`. |

## Running the checks

With [apace-author built](../apps/author/readme.md#build), run both scripts from the repository root.

```sh
python3 docs/fixtures/service/check.py
python3 docs/fixtures/host/check.py
```

The [first script](fixtures/service/check.py) verifies the original digest and passes raw bytes, including malformed variants, to a bounded [Apace reader](fixtures/service/reader.apace). It accepts at most 4,096 input bytes for this experiment. Its one-byte result is `X` for malformed, `U` for unsupported or `D` for a different message length or slot count after layout checks. For one slot and a six-byte message it reports `W` for a slot wider than six and `V` otherwise. These are fixture observations only. The script never runs image instructions.

The [second script](fixtures/host/check.py) tests the [host state machine](host-examples.md#run-the-writer-model) separately, including 7,168 handover schedules. It supplies model events in place of native calls.

During design a separate x86-64 emulator ran the unedited bytes. For each of `ok=12\n`, `ok=13\n`, six zero bytes and six `ff` bytes, test every cursor below six with every legal progress count and each zero-progress reply. Include the silent finish for 40 cases per message. For both lines, exercise every positive partition with one blocked attempt inserted before each possible advance in turn. All 224 runs produced exactly the line. These temporary checks exercise the example. Neither script supplies a native verifier or an isolation boundary.
