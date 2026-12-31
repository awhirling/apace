/* Linux x86-64, glibc. The process owns one return buffer and one DIR *.
 * Only host sees native pointers. Apace supplies a borrowed, read-only
 * 8192-byte array and receives a u32 (UINT_MAX for a failed operation).
 */
.bss
.balign 16
.Lscratch: .skip 8192
.Lvectors: .skip 256                /* 16 pairs of pointer and record count */
.Ldir:     .quad 0
.Largv:    .quad 0
.Largc:    .long 0

.text
.globl main
.type main, @function
main:
    movl %edi, .Largc(%rip)
    movq %rsi, .Largv(%rip)
    jmp body
.size main, .-main

/* Reject unterminated names before passing the borrowed array to libc.
 * Two-path requests use separate 4096-byte slots. Clobbers rdi, rcx, rax.
 */
.macro path offset=0, limit=8192
    leaq \offset(%r9), %rdi
    movl $\limit, %ecx
    xorl %eax, %eax
    repne scasb
    jne .Linvalid
.endm

.section .rodata
.balign 4
.Lops:
    .long .Lcount-.Lops, .Larg-.Lops, .Lword-.Lops, .Lerrno-.Lops
    .long .Lread-.Lops, .Lwrite-.Lops, .Lopenat-.Lops, .Lclose-.Lops
    .long .Lmkdirat-.Lops, .Lunlinkat-.Lops, .Llinkat-.Lops, .Lrenameat-.Lops
    .long .Lexclusive-.Lops, .Lfsync-.Lops, .Lfchmod-.Lops, .Lflock-.Lops
    .long .Lfstat-.Lops, .Lfstatat-.Lops, .Lentropy-.Lops, .Luid-.Lops
    .long .Lpid-.Lops, .Lfdopendir-.Lops, .Lreaddir-.Lops, .Lclosedir-.Lops
    .long .Lplatform-.Lops, .Lvector-.Lops, .Lvector-.Lops, .Lvector-.Lops
    .long .Lvector-.Lops, .Lvector-.Lops, .Lseek-.Lops, .Lfilefits-.Lops
    .long .Lcopywords-.Lops, .Lrun-.Lops, .Lenv-.Lops, .Lsetenv-.Lops
    .long .Lexecutable-.Lops, .Lchdir-.Lops, .Lgetcwd-.Lops, .Lclock-.Lops
    .long .Lexit-.Lops, .Lrun-.Lops, .Lwait-.Lops, .Lpipe-.Lops
    .long .Lfile_limit-.Lops, .Lkill-.Lops, .Lrun-.Lops
.set op_count, (. - .Lops) / 4

.text
.globl host
.type host, @function
host:
    /* edi=op, esi=a, edx=b, ecx=c, r8d=d, r9=data */
    cmpl $op_count, %edi
    jae .Linvalid
    movl %edi, %r10d
    leaq .Lops(%rip), %rax
    movslq (%rax,%r10,4), %rdi
    addq %rax, %rdi
    jmp *%rdi

.Lkill:
    movl %esi, %edi
    movl %edx, %esi
    jmp apace_kill@PLT
.Lfile_limit:
    movl %esi, %edi
    jmp apace_file_limit@PLT
.Lpipe:
    leaq .Lscratch(%rip), %rdi
    jmp apace_pipe@PLT
.Lwait:
    movl %esi, %edi
    jmp apace_wait@PLT
.Lclock:
    leaq .Lscratch(%rip), %rdi
    jmp apace_clock@PLT
.Lexit:
    movl %esi, %edi
    jmp _exit@PLT
.Lgetcwd:
    leaq .Lscratch(%rip), %rdi
    jmp apace_getcwd@PLT
.Lrun:
    movl %esi, %edi
    movl %edx, %esi
    movl %ecx, %edx
    movl %r8d, %ecx
    movq %r9, %r8
    cmpl $41, %r10d
    je apace_spawn@PLT
    cmpl $46, %r10d
    je apace_run_timeout@PLT
    jmp apace_run@PLT
.Lenv:
    movq %r9, %rdi
    leaq .Lscratch(%rip), %rsi
    jmp apace_env@PLT
.Lsetenv:
    movq %r9, %rdi
    jmp apace_setenv@PLT
.Lexecutable:
    leaq .Lscratch(%rip), %rdi
    jmp apace_executable@PLT
.Lchdir:
    path
    movq %r9, %rdi
    jmp chdir@PLT

.Lcount:
    movl .Largc(%rip), %eax
    ret
.Larg:
    cmpl .Largc(%rip), %esi
    jae .Linvalid
    movl %esi, %esi
    movq .Largv(%rip), %rax
    movq (%rax,%rsi,8), %rsi
    movl $8192, %ecx
.Lcopy:
    /* Scan at most ecx bytes. Copy through the NUL and exclude it from
       the reported length. No truncation, including for long arguments. */
    movq %rsi, %rdi
    xorl %eax, %eax
    repne scasb
    jne .Linvalid
    subq %rsi, %rdi
    movq %rdi, %rcx
    leal -1(%rcx), %eax
    leaq .Lscratch(%rip), %rdi
    rep movsb
    ret
.Lword:
    cmpl $8188, %esi
    ja .Linvalid
    movl %esi, %esi
    leaq .Lscratch(%rip), %rax
    movl (%rax,%rsi), %eax
    ret
.Lerrno:
    subq $8, %rsp
    call __errno_location@PLT
    addq $8, %rsp
    movl (%rax), %eax
    ret
.Lfilefits:
    /* Compare the proposed final length with the soft RLIMIT_FSIZE. */
    subq $24, %rsp
    movl %esi, 16(%rsp)
    movl %edx, 20(%rsp)
    movl $1, %edi
    movq %rsp, %rsi
    call getrlimit@PLT
    testl %eax, %eax
    jne .Llimit_done
    movq 16(%rsp), %rdx
    cmpq (%rsp), %rdx
    setbe %al
.Llimit_done:
    addq $24, %rsp
    ret
.Lseek:
    testl %ecx, %ecx
    js .Linvalid
    movl %esi, %edi
    movl %edx, %esi
    shlq $32, %rcx
    orq %rcx, %rsi
    xorl %edx, %edx                 /* SEEK_SET */
    subq $8, %rsp
    call lseek@PLT
    addq $8, %rsp
    sarq $63, %rax                  /* status from the full 64-bit result */
    ret
.Lread:
    cmpl $8192, %edx
    ja .Linvalid
    movl %edx, %edx
    movl %esi, %edi
    leaq .Lscratch(%rip), %rsi
    jmp read@PLT
.Lwrite:
    /* Widen before adding so wrapping lengths cannot pass the check. */
    movl %edx, %edx
    movl %ecx, %ecx
    leaq (%rdx,%rcx), %rax
    cmpq $8192, %rax
    ja .Linvalid
    movl %esi, %edi
    leaq (%r9,%rcx), %rsi
    jmp write@PLT
.Lopenat:
    movl %ecx, %r10d
    path
    movl %r10d, %ecx
    movl %esi, %edi
    movq %r9, %rsi
    xorl %eax, %eax                 /* no vector args to variadic openat */
    jmp openat@PLT
.Lclose:
    movl %esi, %edi
    jmp close@PLT
.Lmkdirat:
    path
    movl %esi, %edi
    movq %r9, %rsi
    jmp mkdirat@PLT
.Lunlinkat:
    path
    movl %esi, %edi
    movq %r9, %rsi
    jmp unlinkat@PLT
.Llinkat:
    leaq linkat@GOTPCREL(%rip), %r10
    xorl %r8d, %r8d
    jmp .Ltwo
.Lrenameat:
    leaq renameat@GOTPCREL(%rip), %r10
    jmp .Ltwo
.Lexclusive:
    leaq renameat2@GOTPCREL(%rip), %r10
    movl $1, %r8d                   /* RENAME_NOREPLACE */
.Ltwo:
    path 0, 4096
    path 4096, 4096
    movl %esi, %edi
    movq %r9, %rsi
    leaq 4096(%r9), %rcx
    jmp *(%r10)
.Lfsync:
    movl %esi, %edi
    jmp fsync@PLT
.Lfchmod:
    movl %esi, %edi
    movl %edx, %esi
    jmp fchmod@PLT
.Lflock:
    movl %esi, %edi
    movl %edx, %esi
    jmp flock@PLT
.Lfstat:
    movl %esi, %edi
    leaq .Lscratch(%rip), %rsi
    jmp fstat@PLT
.Lfstatat:
    path
    movl %esi, %edi
    movq %r9, %rsi
    movl %edx, %ecx
    leaq .Lscratch(%rip), %rdx
    jmp fstatat@PLT
.Lentropy:
    cmpl $256, %esi
    ja .Linvalid
    movl %esi, %esi
    leaq .Lscratch(%rip), %rdi
    jmp getentropy@PLT
.Luid:
    jmp geteuid@PLT
.Lpid:
    jmp getpid@PLT
.Lfdopendir:
    cmpq $0, .Ldir(%rip)
    jne .Linvalid
    movl %esi, %edi
    subq $8, %rsp
    call fdopendir@PLT
    testq %rax, %rax
    jz .Ldir_failed
    /* Start a fresh enumeration even when the caller opened the directory
       before changing its contents (an overlay may cache the old listing). */
    movq %rax, .Ldir(%rip)
    movq %rax, %rdi
    call rewinddir@PLT
    addq $8, %rsp
    xorl %eax, %eax
    ret
.Ldir_failed:
    addq $8, %rsp
    jmp .Lfailed
.Lreaddir:
    cmpq $0, .Ldir(%rip)
    je .Linvalid
    /* A null result is EOF only when readdir leaves errno zero. */
    subq $8, %rsp
    call __errno_location@PLT
    movq %rax, (%rsp)
    movl $0, (%rax)
    movq .Ldir(%rip), %rdi
    call readdir@PLT
    popq %rcx
    testq %rax, %rax
    jnz .Lentry
    cmpl $0, (%rcx)
    jne .Lfailed
    ret
.Lentry:
    /* x86-64 struct dirent has d_reclen at 16 and d_name at 19. */
    movzwl 16(%rax), %ecx
    subl $19, %ecx
    jbe .Linvalid
    cmpl $8192, %ecx
    jbe .Lname
    movl $8192, %ecx
.Lname:
    leaq 19(%rax), %rsi
    jmp .Lcopy
.Lclosedir:
    movq .Ldir(%rip), %rdi
    testq %rdi, %rdi
    jz .Linvalid
    movq $0, .Ldir(%rip)
    jmp closedir@PLT
.Lplatform:
    movl $2, %eax
    ret

/* High nibble selects the destination, low nibble the source. Check both
   word ranges in 64 bits before forming addresses, even for an empty copy. */
.Lcopywords:
    cmpl $256, %esi
    jae .Linvalid
    leaq .Lvectors(%rip), %rax
    movl %esi, %edi
    andl $240, %edi
    andl $15, %esi
    shll $4, %esi
    addq %rax, %rdi
    addq %rax, %rsi
    movl %edx, %edx
    movl %ecx, %ecx
    movl %r8d, %r8d
    movl 8(%rdi), %eax
    shlq $7, %rax
    leaq (%rdx,%r8), %r10
    cmpq %rax, %r10
    ja .Linvalid
    movl 8(%rsi), %eax
    shlq $7, %rax
    leaq (%rcx,%r8), %r10
    cmpq %rax, %r10
    ja .Linvalid
    testl %r8d, %r8d
    jz .Lresized
    movq (%rdi), %rdi
    movq (%rsi), %rsi
    leaq (%rdi,%rdx,4), %rdi
    leaq (%rsi,%rcx,4), %rsi
    leaq (,%r8,4), %rdx
    subq $8, %rsp
    call memmove@PLT
    addq $8, %rsp
    xorl %eax, %eax
    ret

/* Only the checked record number contributes to the 64-bit byte offset. */
.Lvector:
    cmpl $16, %esi
    jae .Linvalid
    shll $4, %esi
    leaq .Lvectors(%rip), %r11
    addq %rsi, %r11
    movl %edx, %edx
    cmpl $25, %r10d
    je .Lresize
    cmpl 8(%r11), %edx
    jae .Linvalid
    shlq $9, %rdx
    addq (%r11), %rdx
    cmpl $26, %r10d
    je .Lfetch
    cmpl $27, %r10d
    je .Lstore
    cmpl $128, %ecx
    jae .Linvalid
    movl %ecx, %ecx
    cmpl $28, %r10d
    je .Lpeek
    movl %r8d, (%rdx,%rcx,4)
    xorl %eax, %eax
    ret
.Lpeek:
    movl (%rdx,%rcx,4), %eax
    ret
.Lfetch:
    leaq .Lscratch(%rip), %rdi
    movq %rdx, %rsi
    movl $512, %eax
    jmp .Lrecord
.Lstore:
    movq %rdx, %rdi
    movq %r9, %rsi
    xorl %eax, %eax
.Lrecord:
    movl $64, %ecx
    rep movsq
    ret

/* Preserve the old vector until calloc succeeds. Copy only the common
   prefix so re-growing a shortened vector also yields zeroed records. */
.Lresize:
    cmpl 8(%r11), %edx
    je .Lresized
    subq $24, %rsp
    movq %r11, (%rsp)
    movq %rdx, 8(%rsp)
    xorl %eax, %eax
    testl %edx, %edx
    jz .Lreplace
    movl %edx, %edi
    movl $512, %esi
    call calloc@PLT
    testq %rax, %rax
    jz .Lno_memory
    movq (%rsp), %r11
    movl 8(%r11), %edx
    testl %edx, %edx
    jz .Lreplace
    cmpl 8(%rsp), %edx
    cmoval 8(%rsp), %edx
    shlq $9, %rdx
    movq (%r11), %rsi
    movq %rax, %rdi
    call memcpy@PLT
.Lreplace:
    movq (%rsp), %r11
    movq 8(%rsp), %rdx
    movq (%r11), %rdi
    movq %rax, (%r11)
    movq %rdx, 8(%r11)
    call free@PLT
    addq $24, %rsp
.Lresized:
    xorl %eax, %eax
    ret
.Lno_memory:
    addq $24, %rsp
    jmp .Lfailed

.Linvalid:
    subq $8, %rsp
    call __errno_location@PLT
    addq $8, %rsp
    movl $22, (%rax)                /* EINVAL */
.Lfailed:
    movl $-1, %eax
    ret
.size host, .-host

.section .note.GNU-stack,"",@progbits
