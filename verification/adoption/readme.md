# Adopt a verified planner change

An issuer can approve the behavior of a reviewed draft once. The implementation author can then rewrite it within the task’s existing write scope. Every rewrite must prove the same input domain, allowed results and actual answers as the reviewed draft. Neither adoption nor verification publishes a file.

Use [explicit repair cases](../../apps/author/readme.md#verify-a-bug-fix) when you already know the intended outcome. [Adoption](../../docs/changes.md#promoting-a-draft) is useful when the draft came first.

## Review the behavior

After [building the authoring tool](../../apps/author/readme.md#build), run from the repository root.

```sh
set -eu
a=apps/author/apace-author
out=$(mktemp -d)
export APACE_TASK_DIR="$out/tasks"
src=verification/tests/changed.apace
reviewed=verification/fixtures/a.apace
"$a" diff "$src" "$reviewed"
"$a" diff "$src" "$reviewed" --json > "$out/report"
cat "$out/report"
```

The [reviewed fix](../fixtures/a.apace) changes 32,896 exact fits. Each must now return `some(size)` in place of `none`. No inputs were gained or lost. The other 8,388,480 admitted inputs retain their guarantees and answers. The report alone gives no permission to make these changes.

Read the full [findings](../readme.md#behavioral-diffs) before deciding. A missing formula means the checker could count the differences but could not summarize them with a single rule. The two programs determine the exact selection. If the outcome is unclear, request a more specific rule before adopting it.

## Record the issuer’s decision

The issuer chooses a task and the report ID independently of the proposed rewrite. Run this step only to authorize the reviewed outcome.

```sh
"$a" focus "$src" plan_write > "$out/focus"
read -r _ base < "$out/focus"
task=$("$a" issue "$src" <<EOF
(task adopt_fit
  (base $base)
  (mode develop)
  (write plan_write contract body)
  (preserve exports))
EOF
)
report=$(cut -d '"' -f 6 "$out/report")
approval=$("$a" adopt "$src" "$reviewed" "$task" "$report")
```

Keep the task and adoption IDs with the assignment. The issuer controls the [task directory and tool configuration](../../apps/author/readme.md#who-controls-the-task). Anyone with that access can record a different decision. The IDs identify records and do not authenticate the issuer.

## Verify a rewrite

The reviewed draft delegates to `step` unconditionally. This rewrite checks for space before calling it. Only the ordinary change on stdin comes from the implementation author.

```sh
"$a" verify "$src" "$task" --adopt "$approval" > "$out/draft.apace" <<EOF
(change $base
  (task $task)
  (set plan_write
    (contract
      (in (size u8) (sent u8) (count u8))
      (out (option u8))
      (require (le sent size))
      (ensure (eq result
        (if (le (sum sent count) size) (some (add sent count)) none)))))
  (set plan_write
    (body (if (gt count (sub size sent)) none (call step size sent count)))))
EOF
cmp "$out/draft.apace" verification/fixtures/base.apace
```

On success, `verify` prints the candidate to stdout and an `established adoption` receipt to stderr. A failure returns nonzero and prints no candidate. Without `--adopt`, the same task still requires exact preservation of the original program.

## What the checker enforces

- Use one [planner](../readme.md#accepted-source) export under exact preservation. The reviewed report must come from an unscoped `diff` with complete coverage, unchanged public identity and interface, no lost inputs and at least one changed input. The change can include gained inputs or altered permissions, even a weaker guarantee with unchanged answers. Review those permissions explicitly.
- The same task must authorize the reviewed edits and the rewrite. The [adoption tool](adopt.draft) compares each definition's label, export, contract and body by stable ID. It asks `propose` to apply the changed parts and requires the result to match the canonical reviewed program byte for byte. Changing private labels still needs permission. Adding, removing or replacing IDs is unsupported. This profile allows one adoption per verification and cannot combine it with `replace` or `extend`.
- The adoption file records the task version, regenerated report and exact reviewed source. The report binds both snapshots, the checker and comparison evidence. Every verification reproduces this record from the supplied base and saved draft. Retain the original base, tools and both records. Changed bytes, including whitespace in the base, require a fresh comparison and decision.
- On every gained input or changed guarantee or answer, the candidate must agree exactly with the reviewed draft. Elsewhere the draft already agrees with the original. A single exact comparison with the draft therefore checks both obligations. Private functions are checked too. The [checker limits](../readme.md#request-and-response) apply separately to each comparison. An unfinished check cannot approve a rewrite.

Run `.build/adoption` from the repository root. The [native suite](tests.draft) checks concurrent decisions, rejected edits, changed evidence and replay.
