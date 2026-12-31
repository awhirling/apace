# Restart a local writer

The [APV 4 recovery experiment](../../docs/recovery-examples.md) shows why a saved cursor cannot tell a writer whether to retry. This [native Apace example](writer.apace) stores the destination stream in a local file. One rename publishes the accepted bytes **and** their receipt.

## Try it

On Apple silicon or Linux x86-64, set `kit` to the absolute path of an [Apace toolkit](../../readme.md#use-apace-in-another-project) built with `apps/build.py`. From the repository root, run the interruption tests or build a writer for a disposable directory.

```sh
set -eu
umask 077
verification/recovery/run.py "$kit"
work=$(mktemp -d)
cat verification/recovery/writer.apace "$kit/lib/process/lib/library.apace" > "$work/source"
"$kit/bin/apace-process" "$work/source" "$work/writer"
(
    cd "$work"
    ./writer init
    ./writer a ok=12 3
    ./writer d 12 1
    ./writer d 12 3
    ./writer recover
    ./writer e 2 3
    ./writer g ok=13 3
    ./writer j 13 3
    ./writer show
)
rm -rf "$work"
```

The first three replies are **3, 1, 1**. Operation `d` accepted just the `1` in `12\n`. Repeating it returns that original count, even after more room opens. The next operation `e` offers `2\n`. The last command prints exactly `ok=12\nok=13\n`.

- `init` creates a new `state` directory. It refuses to reset an existing one.
- `ID TEXT ROOM` offers the rest of one line, with the final newline implicit. Use `''` for a newline alone. IDs `a` through `l` name the twelve starting offsets in order. A three-byte advance from `a` skips `b` and `c`. Each ID fixes the exact suffix in this directory. `ROOM` models one to three available cells at publication. It can vary independently of the request.
- `recover` finishes an outstanding operation. If it can establish that publication never happened, it offers that same suffix under the saved ID with three cells available. If the writer is idle, it does nothing. Retrying the original command also works.
- `show` reads the verified destination, including any acceptance the host has yet to settle.

A successful operation prints its accepted count. Check exit status before using output. Code 64 means invalid arguments, 65 means an unverified state or conflicting request, 74 means an I/O or initialization failure and 75 means the exclusive lock was unavailable. A failed reply can follow a successful commit. Keep the same request until its outcome is known.

## Four boundaries

A worker opens the private directory and takes a nonblocking exclusive lock on it before reading either record. A live, paused worker keeps the lock. After it dies, the next worker synchronizes the directory and checks both records from scratch. The lock stays on the directory across all file replacements.

| Replacement | Durable fact |
|---|---|
| Host intent | The operation ID, committed prefix and exact work determine the pending suffix. The host holds quota for that whole suffix. |
| Provider publication | The destination gains one to three bytes. Its receipt slot records the accepted count and release in the same file. There is no outstanding asynchronous access to the request. |
| Host settlement | The original answer is recorded. Spending increases by the accepted count and the full hold clears. The committed cursor stays put. |
| Host commit | The cursor advances by the recorded count. The answer is consumed and the host retains the receipt with its committed prefix. |

Each replacement writes a new exclusive `next` file, synchronizes and closes it, renames it in place and synchronizes the directory. An abandoned `next` is ignored and discarded before the next save. Missing authoritative files always stop recovery.

The two 72-byte records make the checks small enough to repeat on every command. Offsets start at zero.

| Bytes | Meaning |
|---|---|
| 0–11 | Published prefix in `provider`, committed prefix in `host`, zero padded |
| 12–27 | Directory device and inode, each eight bytes in little-endian order |
| 28–41 | File role, fixture version and the two exact six-byte lines |
| 42 | Absolute end of that file's prefix |
| 43–47 | Host phase (idle 0, pending 1, recorded 2), spent, held, answer and outstanding ID. Zero in the provider. |
| 48–59, 60–71 | Accepted counts and release flags indexed by starting offset. Unused slots stay zero. |

`replay` starts at byte zero and follows receipt counts without crossing a line boundary. `consistent` compares every byte of the reconstructed provider and host with the saved records. The host must end on a receipt boundary. Only an outstanding operation can explain an extra provider receipt, and a recorded answer requires it. Any other disagreement stops the writer. A pending operation excludes all other IDs.

## What the tests establish

[run.py](run.py) builds a temporary worker that pauses on each side of rename. The driver kills the worker with `SIGKILL` and restarts the ordinary executable. Across the two lines it checks eight pending cases with zero through three bytes of hidden progress, six settled cases and six committed cases. It also interrupts recovery itself, races a lock holder, loses a reply, damages records and exercises all twelve one-byte receipts.

This is a process-crash exercise in a trusted, private local directory. It assumes cooperating writers, stable directory identity, atomic rename, working filesystem synchronization and intact history. It cannot detect a rollback to an earlier valid history. In particular, restoring the provider to its exact pre-publication image during a pending operation would erase the evidence needed for recovery. Do not replace the directory or restore individual files.

No network send, peer delivery, power-loss guarantee or APV proof follows from this test. The example has one fixed writer and binding, positive progress at every publication, and enough space to keep every receipt. The [existing queue](../../docs/providers.md) still lacks this recovery guarantee.
