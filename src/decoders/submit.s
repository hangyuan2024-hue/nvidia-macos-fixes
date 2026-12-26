    .intel_syntax noprefix
    .section .code,"ax",@progbits
    .globl submit
# ---- the end of handing over a job (rdi: the channel, edx: the new place in the ring). The place is written through one window of the card, the bell through another:
# without a look back the bell can overtake it, and the card then does not see the job until somebody rings again. The driver's Vulkan half already looks back; this library did not
submit:
    mfence
    mov rcx, qword ptr [rdi + 0x70]
    mov dword ptr [rcx + 0x8c], edx
    mfence
    mov eax, dword ptr [rcx + 0x8c]
    mov eax, dword ptr [rdi + 0x188]
    mov rcx, qword ptr [rdi + 0x180]
    mov dword ptr [rcx], eax
    pop rbp
    xor eax, eax
    ret
