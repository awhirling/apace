// Darwin arm64 process target. All pointers stay on this side of the ABI.
// One process owns argc, argv, one DIR* and an aligned 8192-byte result.
.zerofill __DATA,__bss,Lstate,8216,3
// Sixteen scratch vectors, each a pointer and record count.
.zerofill __DATA,__bss,Lvectors,256,4
.text
.p2align 2
.globl _main
_main:
    adrp x9, Lstate@PAGE
    add x9, x9, Lstate@PAGEOFF
    str w0, [x9]
    str x1, [x9, #8]
    b _body

.macro enter
    stp x29, x30, [sp, #-16]!
    mov x29, sp
.endm

// system(op, a, b, c, d, data). The borrowed data starts at x5.
// Tail calls to libSystem preserve its errno for the next request.
.globl _host
_host:
    cmp w0, #46
    b.hi Linvalid
    adrp x9, Lstate@PAGE
    add x9, x9, Lstate@PAGEOFF
    add x10, x9, #24
    adr x8, Ldispatch
    add x8, x8, w0, uxtw #2
    mov w6, w0
    mov w0, w1
    br x8
Ldispatch:
    b Largc
    b Larg
    b Lword
    b Lerrno
    b Lread
    b Lwrite
    b Lpath             // openat
    b _close
    b Lpath             // mkdirat
    b Lpath             // unlinkat
    b Lpaths            // linkat
    b Lpaths            // renameat
    b Lpaths            // renameatx_np
    b _fsync
    b Lchmod
    b Llock
    b Lstat
    b Lpath             // fstatat
    b Lentropy
    b _geteuid
    b _getpid
    b Lopendir
    b Lnext
    b Lclosedir
    b Lplatform
    b Lvector           // resize
    b Lvector           // fetch
    b Lvector           // store
    b Lvector           // peek
    b Lvector           // poke
    b Lseek
    b Lfilefits
    b Lcopywords
    b Lrun
    b Lenv
    b Lsetenv
    b Lexecutable
    b Lchdir
    b Lgetcwd
    b Lclock
    b __exit
    b Lrun             // spawn
    b _apace_wait
    b Lpipe
    b _apace_file_limit
    b Lkill
    b Lrun             // timed

Lkill:
    mov w1, w2
    b _apace_kill
Lpipe:
    mov x0, x10
    b _apace_pipe
Lclock:
    mov x0, x10
    b _apace_clock
Lgetcwd:
    mov x0, x10
    b _apace_getcwd
Lrun:
    mov w1, w2
    mov w2, w3
    mov w3, w4
    mov x4, x5
    cmp w6, #41
    b.ne 1f
    b _apace_spawn
1:
    cmp w6, #46
    b.ne 2f
    b _apace_run_timeout
2:
    b _apace_run
Lenv:
    mov x0, x5
    mov x1, x10
    b _apace_env
Lsetenv:
    mov x0, x5
    b _apace_setenv
Lexecutable:
    mov x0, x10
    b _apace_executable

Largc:
    ldr w0, [x9]
    ret
Larg:
    ldr w8, [x9]
    cmp w0, w8
    b.hs Linvalid
    ldr x8, [x9, #8]
    ldr x1, [x8, w0, uxtw #3]
    enter
Lcopy:
    mov x0, x10
    mov x2, #8192
    bl _strlcpy
    cmp x0, #8192
    b.hs Lbad
    b Lreturn
Lword:
    mov w8, #8188
    cmp w0, w8
    b.hi Linvalid
    ldr w0, [x10, w0, uxtw]
    ret
Lerrno:
    enter
    bl ___error
    ldr w0, [x0]
    b Lreturn
Lread:
    cmp w2, #8192
    b.hi Linvalid
    mov x1, x10
    mov w2, w2          // size_t
    b _read
Lwrite:
    mov w2, w2
    add x8, x2, w3, uxtw
    cmp x8, #8192
    b.hi Linvalid
    add x1, x5, w3, uxtw
    b _write
Lfilefits:
    // Compare the proposed final length with the soft RLIMIT_FSIZE.
    enter
    sub sp, sp, #32
    mov w8, w0
    orr x8, x8, x2, lsl #32
    str x8, [sp, #16]
    mov w0, #1
    mov x1, sp
    bl _getrlimit
    ldr x8, [sp, #16]
    ldr x9, [sp]
    add sp, sp, #32
    cbnz w0, Lfailed
    cmp x8, x9
    cset w0, ls
    b Lreturn
Lseek:
    tbnz w3, #31, Linvalid
    mov w1, w2
    orr x1, x1, x3, lsl #32
    mov w2, wzr         // SEEK_SET
    enter
    bl _lseek
    // Return a status. The low word of a successful offset may be UINT_MAX.
    asr x0, x0, #63
    b Lreturn

// A one-name request owns the full payload. A two-name request gives
// each path 4096 bytes. Check both terminators before calling libSystem.
.macro check_name ptr, capacity
    mov x8, \ptr
    add x11, x8, #\capacity
1:
    ldrb w12, [x8], #1
    cbz w12, 2f
    cmp x8, x11
    b.lo 1b
    b Linvalid
2:
.endm
Lchdir:
    mov x0, x5
    check_name x0, 8192
    b _chdir
Lpath:
    mov x1, x5
    check_name x1, 8192
    cmp w6, #6
    b.eq Lopen
    cmp w6, #8
    b.eq Lmkdir
    cmp w6, #9
    b.eq Lunlink
    mov w3, w2
    mov x2, x10
    b _fstatat
Lopen:
    enter
    // Darwin variadic arguments are stack-passed, including openat's mode.
    sub sp, sp, #16
    uxth w3, w3
    str x3, [sp]
    bl _openat
    add sp, sp, #16
    b Lreturn
Lmkdir:
    uxth w2, w2
    b _mkdirat
Lunlink:
    b _unlinkat
Lpaths:
    mov x1, x5
    add x3, x5, #4096
    check_name x1, 4096
    check_name x3, 4096
    cmp w6, #10
    b.eq Llink
    cmp w6, #11
    b.eq Lrename
    mov w4, #4          // RENAME_EXCL
    b _renameatx_np
Llink:
    mov w4, wzr
    b _linkat
Lrename:
    b _renameat
Lchmod:
    uxth w1, w2
    b _fchmod
Llock:
    mov w1, w2
    b _flock
Lstat:
    mov x1, x10
    b _fstat
Lentropy:
    cmp w0, #256
    b.hi Linvalid
    mov w1, w0
    mov x0, x10
    b _getentropy

Lopendir:
    ldr x8, [x9, #16]
    cbnz x8, Linvalid
    enter
    bl _fdopendir
    cbz x0, Lfailed
    adrp x9, Lstate@PAGE
    add x9, x9, Lstate@PAGEOFF
    str x0, [x9, #16]
    mov w0, wzr
    b Lreturn
Lnext:
    enter
    // readdir returns NULL for both EOF and error.
    bl ___error
    str wzr, [x0]
    adrp x9, Lstate@PAGE
    add x9, x9, Lstate@PAGEOFF
    ldr x0, [x9, #16]
    cbz x0, Lbad
    bl _readdir
    cbz x0, Lend
    add x1, x0, #21     // arm64 struct dirent.d_name
    adrp x9, Lstate@PAGE
    add x9, x9, Lstate@PAGEOFF
    add x10, x9, #24
    b Lcopy
Lend:
    bl ___error
    ldr w0, [x0]
    cbnz w0, Lfailed
    b Lreturn
Lclosedir:
    ldr x0, [x9, #16]
    cbz x0, Linvalid
    str xzr, [x9, #16]
    b _closedir
Lplatform:
    mov w0, #1
    ret

// High nibble selects the destination, low nibble the source. Check both
// word ranges in 64 bits before forming addresses, even for an empty copy.
Lcopywords:
    cmp w0, #256
    b.hs Linvalid
    adrp x9, Lvectors@PAGE
    add x9, x9, Lvectors@PAGEOFF
    and w11, w0, #0xf0
    ubfiz x12, x0, #4, #4
    add x11, x9, x11
    add x12, x9, x12
    mov w4, w4
    ldr w8, [x11, #8]
    add x13, x4, w2, uxtw
    cmp x13, x8, lsl #7
    b.hi Linvalid
    ldr w8, [x12, #8]
    add x13, x4, w3, uxtw
    cmp x13, x8, lsl #7
    b.hi Linvalid
    cbz w4, Lresized
    ldr x0, [x11]
    ldr x1, [x12]
    add x0, x0, w2, uxtw #2
    add x1, x1, w3, uxtw #2
    lsl x2, x4, #2
    enter
    bl _memmove
    mov w0, wzr
    b Lreturn

// Only the checked record number contributes to the 64-bit byte offset.
Lvector:
    cmp w0, #16
    b.hs Linvalid
    adrp x9, Lvectors@PAGE
    add x9, x9, Lvectors@PAGEOFF
    add x9, x9, w0, uxtw #4
    ldr w8, [x9, #8]
    cmp w6, #25
    b.eq Lresize
    cmp w2, w8
    b.hs Linvalid
    ldr x8, [x9]
    ubfiz x2, x2, #9, #32
    add x8, x8, x2
    cmp w6, #27
    b.ls Lrecord
    cmp w3, #128
    b.hs Linvalid
    cmp w6, #28
    b.eq Lpeek
    str w4, [x8, w3, uxtw #2]
    mov w0, wzr
    ret
Lpeek:
    ldr w0, [x8, w3, uxtw #2]
    ret
Lrecord:
    // fetch: vector to result buffer. store: borrowed array to vector.
    csel x9, x10, x8, lo
    csel x1, x8, x5, lo
    mov w0, #512
    csel w0, w0, wzr, lo
    mov w2, #8
1:
    ldp q0, q1, [x1], #32
    ldp q2, q3, [x1], #32
    stp q0, q1, [x9], #32
    stp q2, q3, [x9], #32
    subs w2, w2, #1
    b.ne 1b
    ret

// Prepare the replacement before changing the vector. calloc supplies
// zeroes even when re-growing a previously shortened vector.
Lresize:
    cmp w2, w8
    b.eq Lresized
    enter
    sub sp, sp, #16
    stp x9, x2, [sp]
    mov x0, xzr
    cbz w2, Lreplace
    mov w0, w2
    mov x1, #512
    bl _calloc
    cbz x0, LnoMemory
    ldp x9, x2, [sp]
    ldr w8, [x9, #8]
    cbz w8, Lreplace
    cmp w2, w8
    csel w2, w2, w8, lo
    lsl x2, x2, #9
    ldr x1, [x9]
    bl _memcpy
Lreplace:
    ldp x9, x2, [sp], #16
    ldr x8, [x9]
    str x0, [x9]
    str w2, [x9, #8]
    mov x0, x8
    bl _free
    mov w0, wzr
    b Lreturn
LnoMemory:
    add sp, sp, #16
    b Lfailed
Lresized:
    mov w0, wzr
    ret

Linvalid:
    enter
Lbad:
    bl ___error
    mov w8, #22         // EINVAL for a rejected ABI request
    str w8, [x0]
Lfailed:
    mov w0, #-1
Lreturn:
    ldp x29, x30, [sp], #16
    ret
