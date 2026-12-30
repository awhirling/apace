# Accord as one Apace program

This compatibility preview implements all 17 Accord commands in Apace. It links the existing four Apace workers as private functions alongside the new CLI, store, snapshot, comparison and history code. The [process target](../../../compiler/process/readme.md) supplies system calls through the same platform assembly used by other native Apace programs. The build needs no Accord C sources. Running the result needs no compiler, worker executables or shell.

**Use disposable local stores.** The preview reads and writes the same record format as the reference tests, with lower capacity limits. It does not migrate an existing installation.

## Try it

From the Apace repository root, use a trusted native compiler B in `b` and a separate Accord source directory. The example assumes sibling checkouts. The [build](build.sh) checks the canonical workers from Accord revision `7a02f71`. It reads only `store.apace`, `graph.apace`, `compare.apace` and `history.apace` from that directory.

```sh
set -eu
umask 077
work=$(mktemp -d)
compiler/process/build.sh "$b" "$work/target"
verification/accord/native/build.sh ../accord "$work/target" "$work/app"
ac=$work/app/accord
mkdir "$work/store" "$work/project"
cp docs/fixtures/reverse.apace "$work/project/source"
snap=$("$ac" snapshot "$work/store" "$work/project" --source source)
"$ac" verify-snapshot "$work/store" "$snap"
"$ac" checkout "$work/store" "$snap" "$work/recovered"
cmp "$work/project/source" "$work/recovered/source"
project=$("$ac" id)
"$ac" checkpoint "$work/store" "$project" "$snap" \
    --parent none --author "$("$ac" id)" --event "$("$ac" id)"
"$ac" verify-history "$work/store" "$project" --full
```

| Commands | Implementation |
|---|---|
| `key`, `put`, `get`, `verify` | [Immutable objects](objects.apace), exclusive linking, exact comparison on duplicate publication and verification before output |
| `snapshot`, `checkout` | [Path selection and staging](paths.apace), [construction](construct.apace) and exclusive publication of the completed tree |
| `verify-snapshot`, `program` | [Reconstruction](recover.apace) and read-only regeneration of the snapshot key from the recovered project |
| `diff` | [Verified indexes](diff.apace), the original merge decisions and [text or JSON output](diff-report.apace) |
| `id`, `checkpoint`, `restore` | [CLI](cli.apace), [history transitions](history.apace) and [atomic catalog updates](catalog.apace) |
| `head`, `log`, `resolve`, `receipt`, `verify-history` | [Event records and reports](events.apace), replay and a disposable [private cache](cache.apace) |

Keep full keys quoted, including their space. A successful object write returns the key after linking and syncing. A failed write or lost reply may leave a complete object or checkpoint. Retry the same checkpoint with its original event ID to recover its receipt.

## Bounds and trust

| Item | Preview limit |
|---|---|
| Ordinary files, notes and standalone objects | 16 MiB each |
| Combined selected file contents, including source | 64 MiB, counting each path even if two files have the same contents |
| Selected files and source definitions | 1,024 files and 1,024 definitions |
| Source input and canonical program | 1 MiB each. The combined input includes one separator per source file. |
| Combined paths, ordinary file keys and source bytes | 2,076,668 bytes |
| File map, graph or individual source part | 1 MiB each |
| Project history | 2,048 checkpoint events and 8,192 distinct definition IDs over the entire history |
| Project-relative path | 4,095 bytes, at most 255 bytes per component |

All limits apply together. An unchanged checkpoint uses one event. At the limit, existing receipts and exact retries still work. A new event fails and the catalog stays unchanged. Reads reject larger histories.

Save only named files under a stable project root. Use a private local filesystem with ordinary hard links, directory locking, sync and exclusive rename support. The preview requires access to inspect ancestors of selected roots to keep project data separate from the store. These tests do not simulate a power loss or a hostile local owner.

The build binds a fresh private directory under the installation for verification markers. Keep that directory as trusted as the executable and outside projects and stores. Rebuild when moving the installation. A marker names an exact ordered catalog prefix, including unchanged events. Reuse skips the corresponding transition decisions. It still checks every record, note and snapshot dependency and rebuilds identity history. Use `--full` to replay decisions too. A missing or unusable cache falls back to replay.

## Inspect and test

For a reproducible, cache-free stream, use the same inputs as above. The authoring tool can focus on a single definition across the assembled program.

```sh
verification/accord/native/build.sh ../accord "$work/target" --source > "$work/accord.apace"
apps/author/apace-author focus "$work/accord.apace" ac_commit
verification/accord/native/tests/run.sh "$b" ../accord
verification/accord/native/tests/assets.sh "$ac"
verification/accord/native/tests/long.sh "$ac"
```

The [test runner](tests/run.sh) copies the reference project's black-box tests and fixtures to a private directory. Run it only with a trusted checkout. It checks object limits and races, four exact planner revision keys, snapshot recovery, comparison and concurrent checkpoints. The [planner exercise](../readme.md) adds verified change replay.

The [interruption tests](tests/recovery.sh) add checked faults to a disposable Apace build and recover with the ordinary executable. The [cache tests](tests/incremental.sh) compare two private installations, change unchanged-event receipts and damage referenced objects after a verified replay.

The [project tests](tests/projects.sh) save and recover compiler B, the authoring tool, the assembled Accord program and a source with 1,024 definitions. Each checkout must preserve the original bytes and each exported program must match the author's canonical stream.

The separate [large file tests](tests/assets.sh) exercise the exact file, note and project limits. They check the expected snapshot key, retry a binary note through standard input and reject a stored map over the limit.

The [long history tests](tests/long.sh) construct an ordered series of unchanged receipts, check reuse across growing catalogs and append the final checkpoint through the CLI. They require a working private cache and either `sha256sum` or `shasum`.

Ordinary files stay in the object store. The project buffer holds their verified keys and the original text of source files. Checkout verifies each object before writing its contents to the staging directory.

The [object bindings](store.sh) specialize worker definitions for 8 KiB and 1 MiB arrays, retaining the existing key grammar and computation. Comparison uses two 4 MiB index regions. The [project buffer](common.apace) starts with a little-endian file count followed by 1,024 entries of five words each. Each entry records path offset and length, content offset and length, then a kind for plain file, executable or source. Paths are sorted by their exact bytes. No private buffer or cache layout is part of the stored format.
