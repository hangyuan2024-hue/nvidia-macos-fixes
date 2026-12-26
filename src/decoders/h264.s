    .intel_syntax noprefix
    .section .code,"ax",@progbits
    .globl from264, ask
# ---- the H.264 decoder had a copy of the old wait of its own: cell rbx, value r14d, channel r13, handed over at [rbp-0x50]. r12 and r15 are free here
from264:
    movsd xmm0, qword ptr [rbp - 0x50]
    mov rdi, rbx
    mov esi, r14d
    mov r12, r13
    call wait_new
    jmp back264
# ---- the card's firmware says which speed step it is in (r13: the channel)
ask:
    sub rsp, 24
    mov rdi, qword ptr [r13]
    mov esi, dword ptr [rdi + 0x28]
    mov edx, 0x20802068
    lea rcx, [rsp + 8]
    mov dword ptr [rcx], 0
    mov r8d, 4
    call rm_ctrl
    add rsp, 24
    ret
