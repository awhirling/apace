# Apace 0 · Rechecking a release

Worked cases for the [trust model](trust.md). The publisher changes keys. The old key later comes under suspicion. Finally the builder loses permission to report builds. **Which statements can a reader still rely on?**

Use the [simulated reversal project](apa-examples.md#supply-a-test-policy). One operator controls all the example keys. All times below are readings of a simulated clock. The snapshots are expired in real time. None changes trust in Apace.

## Start with the request

Request project `@65eb89387e2c0b8d3050477e1c67498f`, version `(0 1 0)`, the original [Linux recipe](fixtures/reverse.elf.apb) and the [first signed build](fixtures/apa/build.apa). Require one eligible publisher selection, its eligible build and both tool links to the [seed reproduction](fixtures/apa/seed.apa). Check the separate [reproduction](fixtures/apa/rebuild.apa) on its own merits.

For this exercise trust the first body digest below and require at least two root keys. Allow the project to assign issuers for those exact roles. Use the latest installed revision until its expiry. Assume no local exclusions. The exercise checks the origin requirement only. A real requester must provision its own starting point. Requiring independently controlled operators would already fail here.

| Revision | Body bytes | Body digest prefix | Check at | Expires |
|---|---:|---|---:|---:|
| [1](fixtures/trust/1.trust) | 995 | `b9e5b6d0` | 100 | 200 |
| [2](fixtures/trust/2.trust) | 1,199 | `e5a2b6e5` | 200 | 300 |
| [3](fixtures/trust/3.trust) | 1,131 | `4eaefe07` | 300 | 400 |
| [4](fixtures/trust/4.trust) | 1,048 | `082a0e45` | 400 | 500 |

The full initial pin covers the first five lines of revision 1 including their LFs.

```text
hb9e5b6d02e88c8617e3cbfe734450c096d1ffc1487de19877012c267d9afc520
```

## Check the same release four times

Both the [original selection](fixtures/apa/release.apa) and the [renewed selection](fixtures/trust/renewed.apa) identify the identical 610-byte signed build. They have the same issuer ID, different keys and different event IDs. Each row assumes only the indicated revision and its predecessors have been installed.

| Revision | Original selection | Renewed selection | Build | Origin requirement |
|---|---|---|---|---|
| 1 | In scope | Key unrecognized | In scope | Met through the original selection. |
| 2 | Kept by digest | In scope | In scope | Met through either selection. |
| 3 | Key revoked | In scope | In scope | Met only through the renewed selection. |
| 4 | Key revoked | In scope | Scope removed | Blocked at the build. |

**1. Match the recipe.** The builder may reproduce the seed and report a build with recipe digest beginning `379722dc`. Hash the first 349 bytes of the APB including LF. The rebuilder's scope instead names the whole 1,232-byte record. A [source label edit](apb-examples.md#different-recipe-identical-image) leaves the ELF unchanged but changes both digests. Neither permission covers the edit.

**2. Change keys.** The publisher's public key changes from `kc7fe…` to `k4e77…`. The roots retain just the old 452-byte APA whose digest begins `585f9685`. A different signature over the same subject, a different event or a claimed earlier date cannot use that keep. Without the keep and without the renewed selection, the new decision would lack a publisher.

**3. Withdraw the old key.** The original signature still verifies. A reader replaying its earlier decision can explain why it counted then. For a new decision it must use the replacement statement. Remove that statement from the available files and the publisher requirement is unresolved. A new statement selecting [the second run](fixtures/apa/repeat.apa) would conflict with the saved selection even though both runs produced identical executables.

**4. Narrow the builder's permissions.** The builder retains permission to reproduce the seed. Its key and issuer ID are unchanged. Removing just `built` breaks both build paths. A reader can give a short explanation.

```text
Release 0.1.0 cannot be accepted under revision 4.
  The publisher selected build d01125e2.
  The builder no longer has permission for recipe 379722dc.
  The seed and reversal reproduction statements still qualify.
```

The reader can reuse a checked reproduction. It cannot substitute that event for the selected build. All six APA files have `(time none)`. None of these decisions establishes that an issuer held a role at the original signing time.

## Check the root change

Call the three keys in revision 1 `A B C` in printed order. Revision 2 lists `B C D`. Each set requires two signatures on **revision 2**.

| Signatures | Old set | New set | Result |
|---|---|---|---|
| `A B D` as supplied | A B | B D | Accept. |
| `A B` | A B | B | Missing new approval. |
| `B D` | B | B D | Missing old approval. |
| `B B` | B | B | Reject the duplicate. |
| `B C` | B C | B C | Accept the same body. Its successor still matches. |

After [building the tools](fixtures/readme.md), run the [fixture check](fixtures/trust/check.draft) with OpenSSL 3 or later.

```sh
.build/fixture-trust
```

It checks the pinned endpoints, predecessor links, nine root signatures, both thresholds at each handover and the two publisher signatures and key changes. It assumes this fixture layout. It does no enrollment, clock checking, general policy evaluation or program execution.

## Offline and conflicting histories

| Situation | Expected decision |
|---|---|
| Revision 2 at time 299, then 300 | Usable at 299. At 300 freshness fails. A saved decision remains explainable. |
| Revision 2 at time 250, requester requires at least 3 | Insufficient even before expiry. Never silently relax the request. |
| Revision 1 installed, only revision 3 supplied | Report missing revision 2. Do not infer a transition from matching keys. |
| Revision 1 installed, revisions 2 and 3 supplied at 350 | Authenticate both steps. Only revision 3 can support a new decision. |
| Revision 4 installed, revision 2 offered again | Reject rollback. Replaying the old decision leaves the head at 4. |
| Two different valid bodies follow revision 1 | Suspend reliance even if one branch is longer. A body lacking either threshold cannot establish a fork. |
| A successor omits the old publisher's revocation | Reject the successor. Keep the last authenticated state. |
| A trusted clock is unavailable or moves backward | Withhold time-dependent acceptance until the time basis is restored. |
| A decision checked under 3 races with installation of 4 | Recheck before committing. Report the removed build scope. |

Temporary tests evaluated all six statements against all four revisions, including absent and substituted inputs, role and version mismatches, a conflicting publisher selection, a local key exclusion and the expiry boundaries. Separate signed variants exercised both quorums, the fork rule and cumulative withdrawal. The fixture check covers the signature and linkage subset. Protected storage, independent enrollment and real recovery procedures remain deployment responsibilities.
