# Shared command helpers

[cli.draft](cli.draft) contains the helpers shared by the native Apace commands. Append it after a driver’s named definitions before running [`apace-process --init`](../compiler/process/readme.md). The driver supplies the program header and the `run` entry. [cli-test.draft](cli-test.draft) is a small example.

Text arguments are NUL-terminated `(array u8 8192)` values. Leave room for the final zero. Use `io_read` and `io_write` with explicit lengths for binary data.

## Run a tool

Pass each argument separately. Spaces, quotes, wildcards and empty arguments are ordinary data.

```lisp
(let fmt (call cli_add (call cli_cmd (bytes 8192 "printf")) (bytes 8192 "%s"))
(let cmd (call cli_add fmt (bytes 8192 "two words"))
(let inherit (bytes 8192 "-")
  (call cli_run cmd inherit inherit inherit))))
```

The executable and arguments, including terminators, must fit in one 8,192-byte block. Overflow invalidates the command. `cli_run` takes the command and paths for input, output and errors, in order. Use `-` to inherit a stream or `/dev/null` to discard output. Other output files must be new. Check the status before reading any result. An unsuccessful command can leave partial output. The return value is the child’s exit status, 128 plus its signal number, or 4294967295 for a launch or file error.

## Work with files

- `cli_temp` creates a private directory and returns its absolute path. An empty parent selects `TMPDIR`, defaulting to `/tmp`. Check for an empty result before constructing child paths. For publication by link or rename, use the destination’s parent.
- `cli_remove` deletes the files in a flat work directory and then the directory. Pass only a directory created for this operation. Close open directory streams first.
- `cli_stream` copies bytes between open descriptors. The caller closes them. `cli_copy` takes two paths and opens and closes files itself. It supports the same redirections as `cli_run`.
- `cli_digest` returns a 64-character lowercase SHA-256 digest or an empty block on error. It invokes the host’s `sha256sum` or `shasum` directly. When a digest identifies an input, hash and process the same private copy.
