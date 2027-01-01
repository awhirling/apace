# Native process programs

Use the process target for a command that needs arguments, files, directories, locks or child processes. The resulting native executable runs independently of the compiler. **Run only trusted programs.** They can read and change files and run other programs with your account's permissions.

## Read a file

Start at the repository root. Set `c` to a trusted [C2](../c/readme.md) executable. The build uses Apple's command line tools on the Mac or a native C compiler and linker with glibc on Linux.

```sh
set -eu
umask 077
work=$(mktemp -d)
.build/build-process "$c" "$work/tools"
p=$work/tools/apace-process
"$p" --init compiler/process/show.draft > "$work/show.apace"
"$p" --check "$work/show.apace"
"$p" "$work/show.apace" "$work/show"
"$work/show" readme.md > "$work/out"
cmp readme.md "$work/out"
```

[The example](show.draft) checks for a regular file before reading. It streams blocks until EOF, rejects a final symlink and returns 64 for a missing argument. A late error can leave a prefix on stdout. Check the exit status.

Use `--init` once on a new draft, or `--init -` to read the draft from stdin. It adds the [import](import.apace), [I/O functions](io.apace), [byte buffers](buffers.apace) and [file metadata](stat.apace) before resolving names and assigning IDs. Keep the resulting source, including the library IDs. Use [apace-author](../../apps/author/readme.md) for subsequent edits.

Use `apace-process --check SOURCE` on the complete edited program. It compiles without linking or running, accepts quoted byte arrays and points to errors in your source. Use `-` to read from stdin.

For generated canonical streams that already have sorted IDs and all definitions, `apace-process --canonical --check SOURCE` skips the authoring reader. Use `apace-process --canonical SOURCE NEW_EXECUTABLE` to build the executable.

Process programs support [composite records, borrowed array views and bulk updates](../c/readme.md#records-views-and-bulk-updates) with or without a heap budget.

Each value can occupy up to 256 MiB. Both process compilers reserve up to 512 MiB for the largest sum of frame sizes along any chain of `use` bindings. Sibling functions can share storage. Every binding counts, including unused bindings and functions outside the entry’s call tree. The ordinary compiler behind `apace-author check` can reject the same source at its smaller aggregate limit.

## Dynamic collections

Use [vectors and immutable slices](../c/collections/readme.md) for a growing sequence of bytes, words, booleans or records. The compiler checks moves, loans and live storage on each path. With the tools built above, try reversing the bytes of an argument.

```sh
"$p" --init compiler/c/collections/reverse.draft > "$work/reverse.apace"
"$p" --heap-bytes 15872 --check "$work/reverse.apace"
"$p" --heap-bytes 15872 "$work/reverse.apace" "$work/reverse"
"$work/reverse" hello
```

The result is `olleh`. Use the same budget for checking and building. It covers vector backing storage, including the old allocation when a scalar vector grows. Record vectors reserve their checked address range on the first nonempty write. Appending rows leaves earlier rows in place. Fixed frames and other process memory are separate. Budgeted builds always run the collection reader, even with `--canonical`. Use ordinary process mode for programs that manage their own scratch slots.

Private helpers can update [several independent vectors](../c/collections/readme.md#functions-and-control-flow) in one call. Return each owner in parameter order and use `unpack` for the successors. Use `edit` or `extend` to bring a fixed-array view into a vector. Use `copy` to write a loan or frozen slice back into a fixed I/O block.

The [packet example](../c/collections/packet.draft) reads two views of a record field, builds text and word offsets in separate vectors and prints `hello world`. Its two allocations each use one 512-byte block.

```sh
"$p" --init compiler/c/collections/packet.draft > "$work/packet.apace"
"$p" --heap-bytes 1024 "$work/packet.apace" "$work/packet"
"$work/packet"
```

The [line example](../c/collections/records.draft) keeps the text, positions and a frozen input together in an [owned record](../c/collections/readme.md#own-collections-in-a-record). It prints `abc`. The three fields use one block each, including while a helper updates the record.

```sh
"$p" --init compiler/c/collections/records.draft > "$work/records.apace"
"$p" --heap-bytes 1536 "$work/records.apace" "$work/records"
"$work/records"
```

The [catalog example](../c/collections/catalog.draft) stores a [vector of entries in a nested table](../c/collections/readme.md#nest-records-and-build-a-vector-of-rows). It builds the entries in a loop and passes a loan of all three rows to a helper. The table and frozen input use 1,024 bytes together. The program prints `abc`.

```sh
"$p" --init compiler/c/collections/catalog.draft > "$work/catalog.apace"
"$p" --heap-bytes 1024 "$work/catalog.apace" "$work/catalog"
"$work/catalog"
```

The [alphabet example](../c/collections/alphabet.draft) stores 26 [rows with owned fields](../c/collections/readme.md#store-rows-that-own-collections) in one vector. Each row contains a frozen name and a vector of positions. The program borrows each row and prints the lowercase alphabet.

```sh
"$p" --init compiler/c/collections/alphabet.draft > "$work/alphabet.apace"
"$p" --heap-bytes 2048 "$work/alphabet.apace" "$work/alphabet"
"$work/alphabet"
```

The [messages example](../c/collections/messages.draft) stores 99 short messages and one long one. It checks the contents and limits of the packed rows and exits successfully without printing anything.

```sh
"$p" --init compiler/c/collections/messages.draft > "$work/messages.apace"
"$p" --heap-bytes 4608 "$work/messages.apace" "$work/messages"
"$work/messages"
```

See [array and vector transfers](../c/collections/readme.md#move-data-between-arrays-and-vectors) for the lifetime and bounds rules.

## Entry and calls

Keep the ordinary `run` signature with both array lengths zero. Input is empty, even on a pipe. Return a byte exit status and a zero output count. The process writes only when called explicitly. Check for errors after each operation. A later fault or failed contract cannot undo a file operation or retract bytes.

A **block** is `(array u8 8192)`. Functions returning bytes give a pair of the block and a `u32` length, with zeros after the valid prefix. The failure value for lengths and descriptors is `(u32 4294967295)`. Use the length before indexing or subtracting. Path arguments are NUL-terminated byte strings. Reject embedded NULs when accepting names from length-delimited data.

| Function | Behavior |
|---|---|
| `io_argc()`, `io_arg(i)` | Argument count including the executable, and argument bytes. Maximum 8,191 bytes per argument. |
| `io_executable()`, `io_getcwd()` | Absolute path of the running executable or current directory. Check the returned length before using the path. Linux reads the executable path from `/proc/self/exe`. |
| `io_chdir(name)` | Change the working directory. Returns true on success. |
| `io_env(name)` | Read an environment variable. A missing name or failed lookup returns length 4294967295. An empty value has length zero. |
| `io_setenv(name, value)` | Set or replace an environment variable for this process and future children. Both strings, including both NUL terminators, must fit together in one block. Returns true on success. |
| `io_run(args, count, input, output, error)` | Run a child with arguments and three file descriptors, wait for it and return its status. |
| `io_run_timeout(args, count, input, output, error, seconds)` | Run with a limit from 1 to 262143 seconds. On timeout, stop the command's process group and return 4294967294. Other results match `io_run`. |
| `io_closed()` | Pass in place of a descriptor to close that child stream. |
| `io_spawn(args, count, input, output, error)` | Start a child and return its process ID, or 4294967295 on failure. |
| `io_wait(pid)`, `io_kill(pid, signal)` | Wait for a direct child and return its status, or send it a signal and return true on success. Wait once for each child, even after sending a signal. |
| `io_pipe()` | A pair of descriptors for reading and writing, both 4294967295 on failure. |
| `io_poll(fd, milliseconds)` | Wait for input, EOF or a pending error. Returns 1 when ready to read, 0 on timeout or interruption, or 4294967295 on failure. Use 0 milliseconds for an immediate check. The maximum is 2147483647. |
| `io_clock()` | Monotonic time as seconds and nanoseconds within the second. Both are 4294967295 on failure. Use differences to measure elapsed time. |
| `io_exit(status)` | Exit immediately with this byte status. Finish writes and cleanup before calling. |
| `io_read(fd, limit)` | Up to one block. Zero means EOF for a positive request. Short reads are valid. |
| `io_seek(fd, low, high)` | Set the absolute file position to `high × 2³² + low` bytes. Returns false for a high word above 2,147,483,647 or a failed seek. Seeking beyond EOF does not extend a regular file. |
| `io_write(fd, block, count)` | Writes all requested bytes or returns false. Both stream helpers retry interrupted transfers. |
| `io_write_some(fd, block, count)` | Offer 1–8,192 bytes. Returns the number accepted by one write, 0 for a nonblocking stream with no space, 4294967294 for a closed stream or 4294967295 on error. Retries interruptions and handles a broken pipe without terminating the caller. |
| `io_poll_write(fd, milliseconds)` | Same limits and results as `io_poll`, for output readiness, closure or error. Check the next write for actual progress. |
| `io_set_blocking(fd, blocking)` | Enable or disable blocking. Returns true on success. The change also affects descriptors sharing the same open file description, including copies passed to children. |
| `io_file_fits(low, high)` | Check whether a proposed file length of `high × 2³² + low` bytes fits the process's current file size limit. Returns false if the query fails or the length exceeds the signed 64-bit range. |
| `io_file_limit(size)` | Set the soft file size limit in bytes and ignore the file-size signal so writes can report failures. Affects this process and future children. Returns true on success. |
| `io_cwd()`, `io_open(dir, name, kind)` | Use the current directory or a directory descriptor. Kinds 0–3 select read, directory, exclusive creation or read/write with creation and no truncation. |
| `io_stat(fd)`, `io_lookup(dir, name)` | Check `valid` first. See `io_info` for mode, owner, links, device, inode, size and times. Lookup reports a final symlink itself. |
| `io_close(fd)`, `io_sync(fd)`, `io_chmod(fd, mode)` | Close, request filesystem synchronization or set permissions. Check each boolean independently. |
| `io_mkdir(dir, name, mode)`, `io_unlink(dir, name, directory)` | Create a directory, or remove a file or empty directory. |
| `io_move(from, old, to, new, kind)` | Kind 0 creates a hard link, 1 renames with replacement and 2 renames exclusively. Each path has room for 4,095 bytes and a NUL. |
| `io_lock(fd, op)` | Advisory lock. Use 1 shared, 2 exclusive or 8 unlock. Add 4 for a nonblocking request. |
| `io_names(fd)`, `io_next()`, `io_end()` | One directory stream. A successful start takes ownership of the descriptor. Zero length means end. Close the stream even after a failed read. |
| `io_random(count)`, `io_uid()`, `io_pid()` | Up to 256 bytes from the OS, effective user ID and process ID. |
| `io_errno()` | Read the platform error number immediately after a failed system operation. |

Writing past the process's file size limit can terminate the process. Check the final size with `io_file_fits` before starting an optional write that could exceed the limit. This check reserves no space. Check each write and close for errors.

Open uses no-follow on the last component. For untrusted relative paths, validate all components and open each directory separately. When publishing a file, create a private staging file exclusively, finish writing, sync and close it, publish with an exclusive link or rename, then sync changed directories. A failure after publication can leave a complete file in place. The filesystem determines durability.

## Run a command

Pack the executable name and every argument into a single block, each followed by a NUL byte. Include the executable in the count. An argument may be empty. A name containing a slash selects an exact path. A bare name uses `PATH`. No shell expands the arguments.

```lisp
(call io_run (bytes 8192 "printf\x00%s\x00hello world\n")
  (u32 3) (u32 0) (u32 1) (u32 2))
```

The example writes `hello world` and a newline. Zero padding supplies the final NUL. Pass open file descriptors in place of 0, 1 and 2 to redirect stdin, stdout and stderr. The parent keeps its descriptors and shares their file positions with the child.

Check for 4294967295 on a launch or wait error. Otherwise the result is the child's exit code or 128 plus the terminating signal number. The [child process test](tests/child.draft) runs a second copy of itself with redirected files and checks the environment and exact argument bytes.

Use `io_spawn` when the parent needs to communicate with the child before it exits. For example, create a pipe and pass the write end as the child's stdout. Close the parent's copy of the write end, read until EOF, close the read end and then call `io_wait`. Waiting before draining a full pipe can block both programs.

## Grow a byte buffer

Use a [byte buffer](buffers.apace) when the amount of data depends on the input. For example, an editor can keep a window of text in a buffer, replace its contents when the reader scrolls and close it when the window goes away. Set a limit in bytes at runtime. Opening the buffer allocates only its header.

```lisp
(match (call io_buffer_open (u32 4096))
  (none false)
  ((some id)
    (let appended (call io_buffer_push id 65)
    (let closed (call io_buffer_close id)
      (and appended closed)))))
```

| Call | Result |
|---|---|
| `io_buffer_open(limit)` | An optional handle. Zero is a valid limit. A full handle table or a failed allocation returns `none`. |
| `io_buffer_push(id, byte)`, `io_buffer_extend(id, block, count)` | Append one byte or the first `count` bytes from an 8 KiB block. A bad count, exceeded limit or failed resize returns false and preserves the previous length and contents. |
| `io_buffer_length(id)`, `io_buffer_at(id, index)` | Optional length or byte. Indices start at zero. An invalid handle or out-of-range index returns `none`. |
| `io_buffer_truncate(id, length)` | Shorten the visible prefix and keep capacity for reuse. A larger length returns false. |
| `io_buffer_close(id)` | Release storage. Stop using all copies of that handle immediately. A later open can reuse its number. |

The [test program](tests/buffers.draft) runs with the tools built above.

```sh
"$p" --init compiler/process/tests/buffers.draft > "$work/buffers.apace"
"$p" "$work/buffers.apace" "$work/buffers"
"$work/buffers"
```

Buffers share the 16 scratch slots below. Leave a live buffer's slot to the buffer library. The process target does not check ownership. Each buffer uses a 512-byte header and adds data in 512-byte blocks. Growth normally doubles capacity and stops at the rounded-up limit. During a resize both allocations can be live, so budget for two copies including both headers, plus allocator overhead. The byte limit governs one buffer's contents. It gives no whole-process memory guarantee.

## Grow a working set

For a table whose size depends on its input, the process owns 16 scratch vectors numbered 0–15. Each starts empty and holds 512-byte records. The program chooses which IDs to use. Coordinate those IDs across helpers, since every caller shares the same vectors. Contents disappear at process exit.

| Function | Behavior |
|---|---|
| `io_resize(id, count)` | Set the record count. Keep the common prefix and zero any new records. Zero releases the vector. Returns false on invalid ID or allocation failure, leaving the old contents intact. |
| `io_store(id, index, data)` | Copy the first 512 bytes of a block into one record. Return false for an invalid ID or index. |
| `io_fetch(id, index)` | Return the record in a zero-padded block with length 512. On failure return a zero block and length 4294967295. |
| `io_poke(id, index, word, value)` | Write one little-endian `u32` at word position 0–127. Return false on invalid arguments. |
| `io_peek(id, index, word)` | Read one word. An invalid address returns 4294967295, which is also a valid stored value. Check the address independently or use `io_fetch` when the distinction matters. |
| `io_copy_words(dst, to, src, from, count)` | Copy `count` words between scratch vectors. Both offsets count words from the start of their vector. Overlapping ranges in the same vector work in either direction. Invalid IDs or ranges return false and leave the destination unchanged. |

For example, `io_copy_words(id, 127, id, 126, 3)` moves three words one position to the right across a record boundary. The vector needs at least two records. A zero-length copy accepts an offset exactly at the end. Both ranges are checked even when the count is zero.

In a loop, pass an existing block as the last argument to `io_peek_with` or `io_poke_with`. They behave like `io_peek` and `io_poke` and leave the block untouched. This saves building a new block for each word.

Indices start at zero and must be below the current record count. Check that a resize succeeded before using the new records. Resizing can temporarily require space for both sizes and copies the retained records. For repeated appends, reserve space in batches, for example by doubling the count when full. The [scratch tests](tests/scratch.draft) show how to keep records across growth and discard them on shrink.

## Implementation and tests

The [native driver](driver.draft) calls the matching authoring tool and, for budgeted builds, the collection reader. It links the resulting object with the platform runtime to produce an executable.

To inspect the process compiler source, run `.build/assemble macos` or `.build/assemble linux` at the repository root. The [driver](assemble.draft) prints the combined program after checking its digest. The build also checks the compiler image before use.

The [assembler](assemble.apace) is an ordinary Compiler C stream program, so it can run before the process compiler exists. It accepts up to 512 KiB of input. The source must also fit in 512 KiB after each rule. The [live compiler](../live/readme.md) uses the same assembler and limits.

For the process compiler, join these files in order, without added separators.

1. The [system import](import.apace).
2. The [Mac](macos/profile.txt) or [Linux](linux/profile.txt) rules followed by the [shared frame rules](frames.txt).
3. The canonical [Compiler C](../c/readme.md) source for the target.
4. The [layout pass](frames.apace) and the [Mac](macos/process.apace) or [Linux](linux/object.apace) object writer.

Each rule names a match count and function label, followed by the original text on a `-` line and the replacement on a `+` line. Rules apply in order. A missing match or extra occurrence stops assembly. The assembler expands `@prefix` into the 216 bytes of the canonical program header and import, then orders the combined definitions by ID.

The [Mac](macos/readme.md) and [Linux](linux/readme.md) compilers both check the exact first definition and entry shape. They generate relocatable objects and bind that one declaration to a platform call. The small [Darwin](darwin.S) and [Linux](linux.S) assembly files handle native pointers, bounded transfers and the system library calling conventions. The [shared host functions](host.c) handle process launches, paths, the environment and scratch allocation. Scratch vectors of 64 KiB or more use private anonymous mappings. This lets a large table write at either end without initializing the space between them. Only one thread and one shared result buffer are supported.

The [shared assembly rules](frames.txt) save the order in which the cycle check finishes functions and count slots from zero within each frame. The [layout pass](frames.apace) visits callees first. It places each function immediately above the highest end of any function it uses, then translates local slots to that base. The import is a leaf at offset zero. A caller keeps its argument temporaries and results in its own frame, which stays disjoint from all its callees until return. The [frame fixture](tests/frames.draft) exercises overlapping siblings, nested array borrows, zero initialization and a result kept across later calls.

The stream compiler sees a constant failure value in the import body. Its checks and the scalar verifier provide no evidence of process effects. Keep effectful calls out of contracts. This experiment has no effect checker, sandbox, crash recovery guarantee or release qualification.

Run `.build/test "$c" process` for the [shared application cases](tests/run.draft) and platform-specific object tests. Linux also uses GNU `readelf`.

To run just the shared process and collection tests, use `.build/process-tests "$c"`. Add `"$work/tools"` as a second argument to reuse the process tools built above. The argument length checks use `env -S` and `xargs -0`.
