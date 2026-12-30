# Apace 0 · Preservation cases

These fixtures exercise the [change model](changes.md#what-preservation-means). Each comparison starts with an independently issued policy. The same proposal can be valid for an abstract lookup and invalid for a client that needs the first position.

## One lookup, three policies

An index has two entries. Its lookup may miss, but any position it returns must contain the key. The current implementation prefers the left entry. Input names refer to byte values. Output `some(0)` means left and `some(1)` means right.

```lisp
(apace 0)

(fn @3e1ecf77827644be9d118af4a964833a
  (label lookup)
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
    (if (eq left key)
      (some 0)
      (if (eq right key) (some 1) none))))
```

Here are three alternative project declarations. `find` is a handle for the definition ID above. The task uses `(preserve exports)` in each run. The issuer supplies the declaration outside the editable source.

```lisp
(boundary find exact)
```

```lisp
(boundary find contract)
```

```lisp
(boundary find
  (observable
    (match result
      (none false)
      ((some i) true))))
```

The last declaration protects the hit or miss and the client's promised choices about hits and misses. The project allows the implementation to change which matching position it returns. Replacing the old body with this one changes only the tie break.

```lisp
(body
  (if (eq right key)
    (some 1)
    (if (eq left key) (some 0) none)))
```

For `7, 7, 7` the old answer is `some(0)` and the new answer is `some(1)`. The allowed set in both versions is `{none, some(0), some(1)}`. Both answers project to `true`. For `7, 8, 7` only position zero matches. An implementation returning position one there violates its own guarantee.

### Decisions

Grant the necessary write scope and assume no other protected callers, exceptions, budgets or reviews. Each row starts from the original lookup. “Pass” means the checker established this boundary's obligations.

| Change | Exact | Contract | Observable |
|---|---|---|---|
| Prefer the right match | Fail | Pass | Pass |
| Replace the body with `none` | Fail | Pass | Fail |
| Keep the left-first body and forbid position 1 only on ties | Fail | Pass | Pass |
| Keep the body and forbid misses whenever either position matches | Fail | Pass | Fail |
| Keep the body and also permit `some(2)` on ties | Fail | Fail | Fail |
| Exclude ties from `require` | Fail | Fail | Fail |
| Return position 1 when only position 0 matches, with the original contract | Invalid | Invalid | Invalid |

Forbidding position 1 on ties leaves a permitted hit at position zero. That witness establishes the missing choice has a replacement. Forbidding a miss on a hit removes the only result projecting to `false` on those inputs. That strengthens an observable promise. Permitting position 2 would preserve the projected choices on ties but weaken the original guarantee. The raw result inclusion check catches it.

Now add an export `first_match` with an exact rule. Its body forwards the lookup result and its contract permits either matching position. Changing `lookup` to prefer the right still passes its own observable rule. The unchanged export fails on `7, 7, 7`. Either keep its old tie break or get independent authority to change it. The successful helper comparison cannot discharge this caller's obligation.

### Combined observations

Suppose two clients protect different components of a boolean pair. The old guarantee permits `(false, false)`, `(false, true)` and `(true, true)`. Remove only `(false, true)` and keep returning `(false, false)`. Each component still permits both booleans. Checking each component independently would pass. The combined observation loses one permitted pair, so the change fails.

### Finite reference check

Enumerate all 16,777,216 triples. For each triple construct the old allowed set from `none`, plus `some(0)` if left matches and `some(1)` if right matches. These are the only possible successes because the guarantee tests the position as well as the key. Construct the candidate set separately. Compare inclusion, equality, projected choices and actual answers independently.

| Finding | Number of inputs |
|---|---|
| Neither entry matches | 16,646,400 |
| Exactly one entry matches | 130,560 |
| Both match | 256 |
| Actual positions change under right preference | 256 |
| Hit or miss changes under right preference | 0 |
| Actual hits disappear under unconditional refusal | 130,816 |
| Projected choices change when forbidding position 1 only on ties | 0 |
| Projected choices change when forbidding misses on hits | 130,816 |

For a domain extension, use the [invalid cursor case](change-examples.md#extending-the-domain) without an `extend` clause. Under `contract` it passes because no old promise is lost. Under `exact` and `observable` the new domain fails. With the issued `extend` clause every rule requires the requested refusal on the selected inputs. The old implementation alone cannot fulfill the request.

## An outcome with several valid answers

The developer wants every lookup with at least one match to return a matching position. Either position is fine on ties. Starting with the original lookup under `exact`, the issuer can specify the whole outcome independently of the algorithm.

```lisp
(task require_hit
  (base index_v1)
  (mode develop)
  (write find contract body)
  (preserve exports)
  (replace find
    (when (or (eq left key) (eq right key)))
    (expect_where
      (match result
        (none false)
        ((some i)
          (or (and (eq i 0) (eq left key))
              (and (eq i 1) (eq right key))))))))
```

In the guarantee, replace `(none true)` with `(none (not (or (eq left key) (eq right key))))`. Both tie breaks now pass. The original contract fails because it still permits a miss. A candidate guaranteeing only the left position on ties fails because the requested allowed set includes both. At `7, 7, 7` the removed permission to return `none` witnesses a meaningful change even if the implementation stays untouched. Every no-match input must still return `none`.

## From Vibe to a verified repair

Start at [`s1`](change-examples.md#authorizing-an-exact-fit-repair), whose planner refuses exact fits. During Vibe the agent edits the contract and implementation. A single success at `6, 3, 3` gives a useful witness. To claim that *only* exact fits change, verify the selection and its complement.

```lisp
(diff repair_report
  (compare s1 draft)
  (target caller)
  (rule exact)
  (domain complete unchanged)
  (allowed complete
    (when (eq (sum sent count) size))
    (removed none)
    (added (some size)))
  (returned complete
    (when (eq (sum sent count) size))
    (before none)
    (after (some size))))
```

The report handle binds the complete inputs and evidence, including the exact draft revision. The checker establishes the same domain on both sides. On 32,896 exact fits, including 256 empty writes at the end, the allowed singleton and returned value change together. On the other 8,388,480 admitted inputs both agree. No out-of-domain call is needed.

A developer could see this summary.

> Writes that exactly fill the buffer now succeed, including empty writes at the end. All other inputs keep their previous behavior. A three-byte write at position three in a six-byte buffer now returns position six.

If an independently authorized request already covers that outcome, issue the ordinary [repair task](change-examples.md#authorizing-an-exact-fit-repair) without another question. Otherwise the issuer can record one decision on the complete finding.

```lisp
(task adopt_repair
  (base s1)
  (mode develop)
  (write caller contract body)
  (preserve exports)
  (adopt caller repair_report))
```

| Event | Required behavior |
|---|---|
| Only examples were checked | Mark coverage partial. Keep the draft. An attempted adoption still lacks evidence. |
| The draft omitted empty writes | Refute the claimed report on `6, 6, 0`. A narrower report cannot satisfy a request covering all exact fits. |
| The draft returns the reviewed answer but newly permits `none` on an exact fit | Fail the adopted guarantee even if every execution still agrees. |
| The agent changes the algorithm and proves the same repair | Retain the decision. Recheck the implementation. |
| The agent also changes shorter writes | Reject the extra difference outside the adopted region. |
| A helper changed the head's result on a selected input | Return `conflict` even if the caller's source is identical. |
| A cached comparison used the hit observer and the project now protects the index | Refresh the stale task and recheck under the new rule. |
| Policy allows the lookup tie break with no full diff requested | Check the required observations. Skip the optional raw answer diff. No review is needed. |

## Evolving an export

Keep `lookup` and add `lookup_v2` with an independent contract that guarantees a hit when possible. `next_lookup` binds a fresh ID and `hit_contract` binds the complete issued contract from the [multiple-answer case](#an-outcome-with-several-valid-answers). The following are task clauses in two separate changes, each with the appropriate creation or export write authority.

```lisp
(add_export next_lookup lookup_v2 hit_contract exact)
```

The new implementation may prefer the right on ties. An old exact `lookup` must still prefer the left and retain its original guarantee. A wrapper that simply forwards the new right-first answer fails on `7, 7, 7`. Keeping the old implementation while clients migrate passes.

```lisp
(retire_export find lookup)
```

If a supported client still needs `lookup`, keep it available. Once the project's compatibility obligations are discharged and retirement is authorized, remove its public binding and retain the private definition. Neither a fresh name nor a successful source check transfers [unfinished work](change-examples.md#an-accepted-change-can-still-be-unsafe-to-activate).
