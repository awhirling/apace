# Apace 0 · Concurrency cases

These cases exercise [concurrency and scheduling](concurrency.md) with the existing stream writer and allocator. Use model adapters. No case needs a live connection or a particular number of cores.

## A writer with two inbox places

Bind one instance to each client. This deployment fragment uses [`flush_reply`](effect-examples.md#sending-a-partial-reply) as its turn. A message is an already formatted six-byte line. The state is the cursor into the current line. `client_a` identifies a binding requirement for the host.

```lisp
(instance a
  (inbox (array u8 6) 2)
  (state u32 (u32 0))
  (turn @be1846a3ca87418fb34ed07cef5ed514)
  (commit @8a8c2c5849bd4b688d9cd2aa03a8c697)
  (bind tx client_a))
```

The commit function keeps an incomplete line at the head. It releases the line only after all six bytes have been accepted. A closed stream or denied write leaves the failure and cursor available to the supervisor.

```lisp
(apace 0)

(fn @8a8c2c5849bd4b688d9cd2aa03a8c697
  (label commit_reply)
  (export commit_reply)
  (contract
    (in (before u32) (answer (pair u32 write_status)))
    (out (pair u32 disposition))
    (require
      (and (le before (u32 6))
        (if (eq before (u32 6))
          (eq answer (pair before idle))
          (if (eq (second answer) advanced)
            (and (gt (first answer) before) (le (first answer) (u32 6)))
            (and (eq (first answer) before)
              (not (eq (second answer) idle)))))))
    (ensure
      (and
        (eq (first result)
          (if (eq (first answer) (u32 6)) (u32 0) (first answer)))
        (eq (second result)
          (if (eq (first answer) (u32 6))
            complete
            (if (or (eq (second answer) advanced) (eq (second answer) blocked))
              again
              fail))))))
  (body
    (let cursor (first answer)
      (let outcome (second answer)
        (if (or (eq outcome closed) (eq outcome denied))
          (pair cursor fail)
          (if (eq cursor (u32 6))
            (pair (u32 0) complete)
            (pair cursor again)))))))
```

The invariant for a runnable line is `0 ≤ cursor < 6`. The commit function also handles the turn's silent answer at 6. Test all 40 completed turn cases from the write fixture. For each advanced reply, the remaining byte count strictly decreases or the item completes. A blocked reply preserves the count. To claim eventual success we also need the stream to become ready and eventually accept bytes after any finite prefix.

## One worker, two clients

Start A with lines `41=12\n` and `42=14\n`. Start B with `81=09\n` and a separate stream. Admit A first. The leftmost entry runs next.

| Transition | Ready queue afterwards | What must hold |
|---|---|---|
| Initial admissions | A, B | A has two items and one queue entry. |
| A offers its first line. No answer yet. | B | A still occupies both inbox places. |
| B offers its line. The adapter immediately accepts six bytes. | B | B's resume waits for a dispatch. |
| B resumes and commits | Empty | B is finished while A is still pending. |
| A receives confirmation of three bytes, twice | A | Only the first notification makes the resume ready. |
| A resumes and commits | A | Cursor 3, same head, no free place. |
| A offers `12\n` and receives `blocked` | A | The zero-progress answer needs a resume. |
| A resumes and commits | Empty | The settled writer is now waiting for readiness. |
| A is replaced, then readiness arrives | A | The new owner offers only `12\n`. |
| A starts, receives confirmation of three bytes and resumes | A | Release line 41. The next turn starts line 42 at cursor zero. |

After both inboxes drain, A must have emitted exactly `41=12\n42=14\n` and B exactly `81=09\n`. Either stream can finish first under other reply schedules. A second worker may change that order without changing either client's bytes.

Repeat the [3,645 handover cases](effect-examples.md#replacing-the-service) with readiness signaled before the resume commits, at the transfer boundary when it coincides with a wait, and after parking. For the middle run, signal after parking on waits without a transfer. Across all three runs A must become runnable exactly once per wakeup. An old generation's late callback must never schedule a second writer. A transfer with an uncommitted completion must wait for the original resume.

## Two producers, one remaining place

This file offers a line to a writer. The sender keeps a local correlation number. The host assigns the receiving work ID only on admission.

```lisp
(apace 0)

(fn @74a3d81278a346ec9ee43ddd24f8753c
  (label offer_line)
  (export offer_line)
  (contract
    (in (line (array u8 6)) (number u32))
    (out (pair u32 post_reply))
    (effects (writer (post (array u8 6))))
    (require true)
    (ensure
      (and (requested writer (post line))
        (eq result (pair number reply)))))
  (body
    (use report @e348b064b2a2473984c3ffce43c334b0)
    (issue writer (post line)
      (resume report number))))

(fn @e348b064b2a2473984c3ffce43c334b0
  (label report_admission)
  (export)
  (contract
    (in (number u32) (answer post_reply))
    (out (pair u32 post_reply))
    (require true)
    (ensure (eq result (pair number answer))))
  (body (pair number answer)))
```

Give producers X and Y permission to post to A. A has capacity two and one active head H. Check both admission orders with no intervening release. The first producer receives `enqueued` and the other receives `full`. Repeat with a completion of H racing the posts.

| Atomic order | X reply | Y reply | Remaining queue |
|---|---|---|---|
| X, Y, complete H | `enqueued` | `full` | X |
| Y, X, complete H | `full` | `enqueued` | Y |
| X, complete H, Y | `enqueued` | `enqueued` | X, Y |
| Y, complete H, X | `enqueued` | `enqueued` | Y, X |
| complete H, X, Y | `enqueued` | `enqueued` | X, Y |
| complete H, Y, X | `enqueued` | `enqueued` | Y, X |

Allowing both posts to succeed before H completes violates capacity. Dropping the active head from the count would cause exactly that bug. Delivering X's acknowledgment twice must never append another copy of X. A receiver may finish X before that acknowledgment reaches its sender.

## Fairness without progress

Give X and Y one inbox place each. Both have an active item. X tries to post to Y, and Y tries to post to X. Both receive `full`. If both commit `again`, four fair dispatches restore the starting state.

```text
X starts and posts to Y     full     queue Y, X
Y starts and posts to X     full     queue X, Y
X resumes and keeps X       again    queue Y, X
Y resumes and keeps Y       again    queue X, Y
```

The cycle can repeat forever. Neither a second worker nor a larger finite inbox solves the general case.

If X promises only to attempt delivery, it can record `full` as the final outcome and complete its item. Y's next attempt can then succeed. If X promised delivery, silently completing would break that promise. One solution is to reserve downstream capacity before accepting the upstream obligation. Until the deployment can justify progress, leave a required delivery guarantee unresolved or reject it when a reachable repeating cycle disproves it.

## Parallel allocation work

In [`reserve_two`](memory-examples.md#two-live-allocations), replace the two sequential calls to `mark` inside the second split with this expression.

```lisp
(unpack (x y)
  (par (call mark left 17) (call mark right 34))
  (pair (join x (join y spare)) true))
```

The first call owns the left range. The second owns a disjoint part of the tail. The results always occupy positions `x` and `y` in that order. Run both completion orders for all 28 successful request pairs. Check that failed reservations launch neither arm. Compare all eight bytes with the sequential version.

Using `left` for both calls is a static error. So is reading `left` in one arm while moving it in the other. For `(par (add 255 1) (sub 0 1))` a diagnostic evaluator must report the left addition first even if the right worker finishes first.

## Scheduler conformance cases

| Condition | Required observation |
|---|---|
| Three always-ready instances A, B and C on one worker | Repeat A, B, C. An immediate reply and a pure `again` both yield to the tail. |
| A resume and a new message arrive for the same instance | One runnable entry. The resume commits before any new head starts. |
| A cancellation races the first claim of a withdrawable item | Exactly one wins. Withdrawal releases one place, or the claim makes withdrawal too late. |
| A timeout occurs while a write is pending | No second write, no queue release and no transfer. Other instances can run. |
| A post races an admission close | Preserve the accepted item exactly once or refuse it. Never report success and omit the item. |
| A replacement has one place for two unfinished items | Refuse activation. The old owner retains both items. |
| An immediately replaced instance was already ready | Keep its queue position and ignore any delayed entry for the old generation. |
| Nested `par` runs on a single worker | Finish both arms without waiting for another worker. |

For a native implementation, measure ready-to-run delay, dispatch cost, peak retained memory and throughput separately from adapter wait time. Repeat with one worker, several workers and one continuously busy producer. Check per-instance progress as well as total throughput.
