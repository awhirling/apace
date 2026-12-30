# Apace 0 · Package cases

Design fixtures for [modules, packages and dependencies](packages.md). Use a local inventory and the general source rules. The two packages below have the same external function name. The failing update changes only a dependency pin. A separate repair changes the client.

## A library and its client

For `matches` use the [two-entry lookup](preservation-examples.md#one-lookup-three-policies). Take the first source block for 1.0.0. For 1.1.0 replace only its body with the right-first replacement shown there. Keep this manifest in both releases.

```lisp
(package 0 @a2332ca2ccdc4b75bfcae3383b454495
  (label matches)
  (requires)
  (modules
    (module @23129f06fab14da7a67629ddaf3052b5
      (label lookup)
      (members @3e1ecf77827644be9d118af4a964833a)
      (share)
      (expose))))
```

Canonicalize the manifest and source [together](packages.md#what-identifies-the-bytes). These are the expected inventory records, assuming both are authorized for this exercise.

```lisp
(release 0 @a2332ca2ccdc4b75bfcae3383b454495 (1 0 0)
  hf4fe2dd8655827139f3a5f2ed55c98d7b30ba685bd6d40b3ff5b30ed43414b6a)
(release 0 @a2332ca2ccdc4b75bfcae3383b454495 (1 1 0)
  hbd230d56c1e249982ac752aea0c42b762beee3b940e0dcd1861f1061485da729)
```

The client has the following manifest and one complete source file.

```lisp
(package 0 @55fea484955745b99064781db0a931a6
  (label client)
  (requires
    (need @a2332ca2ccdc4b75bfcae3383b454495 (1 0 0) (2 0 0)
      (imports @3e1ecf77827644be9d118af4a964833a)))
  (modules
    (module @a1cc3bb8901748969d7e882758f72a51
      (label reader)
      (members @8f22739c61fc4e979bbbb92cf82be5ea)
      (share)
      (expose))))
```

```lisp
(apace 0)

(fn @8f22739c61fc4e979bbbb92cf82be5ea
  (label first_match)
  (export lookup)
  (contract
    (in (left u8) (right u8) (key u8))
    (out (option u8))
    (require true)
    (ensure
      (match result
        (none true)
        ((some i)
          (or (and (eq i 0) (eq left key))
              (and (eq i 1) (eq right key)))))))
  (body
    (use find @3e1ecf77827644be9d118af4a964833a)
    (call find left right key)))
```

The client object digest is `hc719810b24c61d586a14e06c1ed73fb1266802dd7f7766f7f72e669b79dc20b9`. The `use` targets the library's definition. The two `lookup` names belong to different packages. Only the client's export is selected for this deployment.

### Starting lock

```lisp
(lock 0
  (root @55fea484955745b99064781db0a931a6)
  (direct
    (@a2332ca2ccdc4b75bfcae3383b454495 (1 0 0) (2 0 0)))
  (selected
    (@a2332ca2ccdc4b75bfcae3383b454495 (1 0 0)
      hf4fe2dd8655827139f3a5f2ed55c98d7b30ba685bd6d40b3ff5b30ed43414b6a)))
```

With only 1.0.0 present, the locked check can proceed offline. Add 1.1.0 to the inventory. A normal build still runs 1.0.0. An explicit update to 1.1.0 changes just the selected version and digest. The caller's source, its package digest, the direct range and every definition ID stay fixed. The resolved snapshot changes.

For either version the canonical client occupies 656 bytes, the canonical lock 232 bytes and the library 541 bytes. Expect 1,429 bytes in each [source bundle](packages.md#one-root-lock). Recover both package objects and the lock from the bundle. Equal lengths alone cannot identify the update.

### What the update changes

Protect the library under the hit-or-miss observer and the client's export under `exact`. Adopt no exceptions. The library still finds a match on precisely the same inputs and the client still meets its own guarantee. Those facts alone miss a change.

| Input `left, right, key` | Old client | Proposed client | Exact check |
|---|---|---|---|
| `7, 8, 9` | `none` | `none` | Pass |
| `7, 8, 8` | `some(1)` | `some(1)` | Pass |
| `7, 7, 7` | `some(0)` | `some(1)` | Fail |

For each of 256 keys exactly one of the 65,536 ordered pairs matches on both sides. Expect 256 changed answers among 16,777,216 triples. The allowed sets are identical everywhere. A checked library publication and a valid new lock still leave the proposed adoption rejected.

One response to the agent can cover all failures. Names here are handles bound to the two actual snapshots.

```lisp
(finding changed_result
  (verdict refuted)
  (boundary client first_match exact)
  (path (client first_match body) (matches lookup body))
  (pin matches (1 0 0) (1 1 0))
  (input 7 7 7)
  (before (some 0))
  (after (some 1)))
```

If the task permits a client repair, change only the client's body to keep the old tie break.

```lisp
(body
  (use find @3e1ecf77827644be9d118af4a964833a)
  (if (eq left key)
    (some 0)
    (call find left right key)))
```

When the left entry matches, the old client always returned `some(0)`. Otherwise only the right entry can match and both library bodies agree. This proof needs the actual lookup body or an equivalent lemma. The library's guarantee permits `none` even on a hit. Expect zero differences after the repair. Publish the updated pin and repair together. With only lock permissions, report the witness and leave the accepted lock alone.

## Two paths to one dependency

Use this small inventory for [version selection](packages.md#adding-and-updating-dependencies). Handles `A`, `B` and `D` stand for distinct package IDs in ascending order **A, D, B**. Each edge imports a public ID available throughout the exercise. The root needs A and B in `[1.0.0, 2.0.0)`. Both need D. D has no requirements.

| Release | Permitted versions of D |
|---|---|
| A 1.0.0 | [1.0.0, 2.0.0) |
| A 1.1.0 | [1.1.0, 2.0.0) |
| A 1.2.0 | [1.2.0, 2.0.0) |
| B 1.0.0 | [1.0.0, 1.2.0) |
| B 1.1.0 | [1.2.0, 2.0.0) |

D is available at 1.0.0, 1.1.0 and 1.2.0. Start each case at 1.0.0 for all three packages. Grant only the listed changes.

| Request | Result |
|---|---|
| Refresh without a targeted change | Keep the existing pins. |
| Require A 1.1.0 alone | D is fixed at 1.0.0. No solution in scope. |
| Require A 1.1.0 and allow D to move | Select D 1.1.0. Keep B 1.0.0. |
| Require A 1.2.0 and allow D to move | No common D. The candidate needs a change on the other path. |
| Require A 1.2.0 and allow B and D to move | Select B 1.1.0 and D 1.2.0. |

In the third case, D becomes required when A is selected. D's ID precedes B's, so the search tries D 1.2.0 before expanding B. Adding B's edge must check the **already selected** D. The upper endpoint excludes 1.2.0. Undo that branch and try D 1.1.0. Reversing the input rows cannot change the answer.

For the fourth case the checker can give the agent the complete reason in two paths.

```text
root → A 1.2.0 → D ≥ 1.2.0
root → B 1.0.0 → D < 1.2.0
B is fixed by the task
```

The agent can show the fifth case as a proposed amendment if needed. The incompatible ranges give no permission to update B. A report that resolution ran out of time would need a different response.

### Independent check

Enumerate all 18 assignments of available versions. Six satisfy both edges. Separately let each of A, B and D be unconstrained or fixed to any one of its releases. This gives 48 requests. For each, filter the six valid assignments by the requested choices. Expect 29 satisfiable requests and 19 impossible ones. Compare with the resolver. Require a valid member whenever one exists. Reverse the two root edges and independently reverse each package's inventory order. Keep the same selected pins on every replay.

## Module and binding checks

Use the [tables manifest](packages.md#membership-and-visibility) with its original four declarations for the table cases. Test one edit at a time.

| Change | Expected result |
|---|---|
| Move `lookup` to a different source file and reorder definitions | Same canonical package object and same calls. |
| Remove `lookup` from `search.share` | Reject the `find` binding in `intern`, including when no client currently calls `intern`. |
| Move `lookup` into `insertion` and remove its former sharing entry | With scope for the move, the local call works. The reference to `first_at` in the moved helper still needs sharing. Recheck visibility. |
| Add the same helper as a member of both modules | Reject multiple ownership, even with just one source definition. |
| A client imports `intern`, instantiates it at `u8`, uses `field` on the inferred hit and names no other table ID | Accept the binding. The result shape travels with the signature. |
| The client also constructs `indexed` by ID | Require that type ID in its direct imports. |
| The client copies `first_at` into an `apply` target | Reject direct use of the private specification. Reading the contract gave no binding. |
| The library explicitly exposes `first_at` instead of sharing it | With authority to publish it, permit direct clients to import it. Protect its total function on all inputs. |
| In the two-path example the root names a public definition in D solely because D appears in the lock | Require a direct edge to the actual owner. |
| Move the [forwarded predicate cycle](behavior-examples.md#a-cycle-through-a-forwarded-predicate) into a client and an algorithm library | The library has no package edge back to the client. The concrete behavior still closes a forbidden call cycle. |

## Reproduction and recovery

- Change a dependency's label without changing the pin. Detect a digest mismatch. With a fresh authorized release of that label edit, recheck the inventory and binding while reusing proofs independent of labels.
- Supply a second object for the same package and version, or move the old ID into another provider. Reject the conflicting release or owner even if the export spelling still matches.
- Load the starting lock with only 1.1.0 available. Report the missing 1.0.0 object. Restoring its verified bytes in a different directory should recover the build without an update.
- Add an unused pin, omit a required pin, or introduce a requirement from D back to A. Reject each graph. A library's own lock cannot override the root's selection.
- Change only the body of a client and regenerate its membership index. Keep the existing lock if the direct ranges and selected closure still match. Recheck affected claims on the new root.
- Change a transitive specification used by an unchanged export. Recheck its contract and preservation with each side's own formula. An [issued observer](specifications.md#which-version-applies) keeps its original meaning.
- Upgrade code used by a [pending service](behavior-examples.md#changing-a-running-service). Its old resume and the confirmed effect still belong to the original snapshot. Installing a new dependency cannot settle the operation or reset its quota.
