/* Only the live command has request 51. Keep the ordinary process
 * interface and its single 8192-byte return block for all other calls. */
#ifdef __APPLE__
#define _host _process_host
#include "../process/darwin.S"
#undef _host
.text
.p2align 2
.globl _host
_host:
    cmp w0, #51
    b.ne _process_host
    mov w0, w1
    mov w1, w2
    mov w2, w3
    mov x3, x5
    adrp x4, Lstate@PAGE
    add x4, x4, Lstate@PAGEOFF
    add x4, x4, #24
    b _apace_live
#else
#define host process_host
#include "../process/linux.S"
#undef host
.text
.globl host
.type host, @function
host:
    cmpl $51, %edi
    jne process_host
    movl %esi, %edi
    movl %edx, %esi
    movl %ecx, %edx
    movq %r9, %rcx
    leaq .Lscratch(%rip), %r8
    jmp apace_live@PLT
.size host, .-host
#endif

/* int live_enter(entry, workspace, pages)
 * Only Compiler C's private calls run below this point. Restore the host
 * stack on both normal return and a branch from any nested fault site. */
#ifdef __APPLE__
.text
.p2align 2
.globl _live_enter
_live_enter:
    stp x29, x30, [sp, #-96]!
    mov x29, sp
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    stp x23, x24, [sp, #48]
    stp x25, x26, [sp, #64]
    stp x27, x28, [sp, #80]
    mov x27, sp
    adr x28, Lfault
    mov x19, x1
    ldp x20, x21, [x2]
    ldp x22, x23, [x2, #16]
    ldp x24, x25, [x2, #32]
    ldr x26, [x2, #48]
    blr x0
    mov w0, wzr
Lfault:
    mov sp, x27
    ldp x19, x20, [sp, #16]
    ldp x21, x22, [sp, #32]
    ldp x23, x24, [sp, #48]
    ldp x25, x26, [sp, #64]
    ldp x27, x28, [sp, #80]
    ldp x29, x30, [sp], #96
    ret
#else
.text
.globl live_enter
.type live_enter, @function
live_enter:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    movq %rsp, %r15
    leaq .Lfault(%rip), %r14
    movq %rsi, %rbp
    cld
    call *%rdi
    xorl %edi, %edi
.Lfault:
    movl %edi, %eax
    movq %r15, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size live_enter, .-live_enter
.section .note.GNU-stack,"",@progbits
#endif
