# Apace 0 · Installing and removing the reversal program

Worked cases for the [local artifact store](installer.md). An operator wants to remove the APX program. A call is still running and another build uses three of the same objects. **How much space can the store recover now?** None. After the call finishes it can recover 2,100 bytes. The remaining build inputs have another owner.

## Plan the installation

Use the [simulated release request](release-examples.md#choose-the-request) at second 100. Keep the same signed build, first authority snapshot, isolated exchange and experimental checking rules. Give the test operator local permission to install and remove this use. Start with the earlier decision and signed history saved, an empty installation and no live work. Treat the model host's permission to admit one call as a separate test input.

These are the ten immutable objects used by the example. Digest prefixes are for display. The store compares full keys. Count LF in the text files and decode the APX hex before counting.

| Object | Digest prefix | Bytes | Kept by |
|---|---|---:|---|
| [Signed authority snapshot](fixtures/release/1.trust) | `26ab65b1` | 1,248 | History |
| [Publisher selection](fixtures/release/release.apa) | `eeace651` | 452 | History |
| [Selected build](fixtures/release/build.apa) | `145ba463` | 449 | History |
| [Reproduction](fixtures/release/rebuild.apa) | `7d23e296` | 454 | History |
| [Complete APB](fixtures/reverse.apb) | `7ea25c6c` | 1,062 | History |
| [Source](fixtures/reverse.apace) | `eb8c89d1` | 851 | APX and Linux |
| [Planner image](../bootstrap/seed/0/products.sha256) | `d42ec622` | 125,310 | APX and Linux |
| [Plan](fixtures/reverse.plan) | `09de781f` | 817 | APX and Linux |
| [Binary image](fixtures/reverse.apx.hex) | `1a3a0193` | 1,345 | APX |
| [Exchange proof](fixtures/reverse.apv) | `57b2d050` | 755 | APX |

The first five objects already occupy 3,665 bytes. Their references identify the other objects without pinning them indefinitely. The APX installation needs all ten, totaling 132,743 bytes. This counts distinct payloads only. Budget separately for catalog entries, decisions, storage overhead, scratch space and the local checker.

Two easy mistakes change the answer. The enrolled trust digest begins `f8216884` and covers the **body**. Store the complete signed file. The planner digest in the APB names a **derived executable**. A checkout containing the [seed inputs](../bootstrap/seed/0/readme.md#what-the-first-build-trusts) can still be missing that object. Report the missing planner. A separate authorized reconstruction can supply it.

### Share one set of build inputs

Now give the [Linux build](fixtures/reverse.elf.apb) a separate retention pin on its source, planner and plan. These three objects match the APX build exactly. Keep other Linux artifacts outside this exercise. The pin grants no permission to run either image.

With those three objects already present, an agent could see the following plan.

```text
install    reversal 0.1.0   exchange_x86_64 0   isolated exchange
reuse      8 objects       130,643 bytes
add        2 objects         2,100 bytes       APX image and APV proof
start      no
```

Use the same installation request whether the store found shared bytes or had to import them. Revalidate every role. In particular, the Linux selection cannot satisfy the APX request.

## Interrupt the operation

Start each case with the same empty installation. Allow the planner, proof and other required inputs to be supplied.

| Last event before interruption | Required result after recovery |
|---|---|
| Some objects copied | No installed entry. Abandon only the interrupted writer's copies and holds. |
| All bytes verified and a successful decision prepared | Still absent. A prepared decision cannot be opened as an installation. |
| Installation transaction in progress | Recover either the whole old state or the whole new state, including the pins and receipt. |
| Commit durable, reply lost | Installed once. The original operation ID recovers the receipt. |
| Commit durable, then removed by another operator | The original receipt still records success. The current entry is absent. Retrying the old operation cannot recreate it. |

Now race the [withdrawal](fixtures/release/2.trust) at second 150 against commit. If revision 2 wins, the preparation under revision 1 is stale. A fresh check rejects the builder. Preserve revision 2 even when abandoning the installation. If commit wins, the bytes remain installed. Refuse the next admission. The new signed snapshot adds 1,117 bytes to protected history in either order.

### Remove during a call

1. Install at revision 1. Admit one call. Give the host its own hold on this use's complete set before exposing the checked image.
2. Remove the installation. A new caller cannot open it. The earlier call still holds all five objects outside history. Restarting the installer leaves that hold intact.
3. Let the host finish and release its hold. Collect the image and proof. The Linux pin still protects 126,978 bytes.
4. Release the Linux pin. Collect the source, planner and plan. Keep the original 3,665 bytes of history. If the operator also accepted revision 2, keep 4,782 bytes instead.

For each of the five objects outside history, change a byte without changing the length. Test both while staged and after commit. Refuse the affected commit or new admission. Report all affected users of a damaged shared object. Restore the exact bytes and recheck. Repairing the planner cannot restore a withdrawn builder permission.

## Run the transition model

The [Apace fixture](fixtures/installer/model.apace) models one prepared request, one possible installation, one active call and one independent build pin. It assumes successful verification at revision 1 and loss of builder authority at revision 2. It never runs the reversal image. With [apace-author built](../apps/author/readme.md#build), run these checks at the repository root.

```sh
python3 docs/fixtures/release/check.py
python3 docs/fixtures/installer/check.py
```

The first checks the signed records and object links. The [second](fixtures/installer/check.py) compiles the model and tests event sequences. Each invocation starts empty under revision 1. The letters below are local test inputs, up to 64 bytes per sequence.

| Event | Effect |
|---|---|
| `P` | Prepare the complete verified set for an empty installation while the builder is eligible. |
| `C` | Consume the preparation. Commit only while the builder remains eligible. |
| `X` | Restart the installer and discard its preparation. The host remains separate. |
| `W` | Accept revision 2, withdrawing the builder. |
| `A`, `F` | Admit a call through an eligible installation, or finish the outstanding call. |
| `R` | Remove the installed entry. |
| `B`, `U` | Pin or release the shared build inputs. |

A disabled or unrecognized event leaves the model unchanged. The six output positions show the authority revision, preparation, installation, active hold, build pin and number of distinct retained objects **outside history**. A dash is an empty position.

```text
PWC       2----0    withdrawal prevented commit
PCWA      2-I--5    installed, new call refused
BPCARX    1--AB5    removed, host and build still retain objects
BPCARXF   1---B3    only the shared build inputs remain
BPCARXFU  1----0    history survives
```

During design an independent traversal checked all nine events from each of the 24 reachable model states. A separate temporary SQLite experiment used the actual ten payloads, including the recovered planner. Abrupt process exits at 16 points during staging and install left 15 absent installations and one complete installation. Checks also covered both withdrawal orders, retries, shared retention and equal-length damage to each of the five replay objects.

Those storage experiments used a temporary adapter. The checked-in model covers the logical transitions. Power loss, storage-provider failures and recovery of a lost host still need tests on an actual implementation.
