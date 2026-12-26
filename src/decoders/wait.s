    .intel_syntax noprefix
    .section .code,"ax",@progbits
    .globl doze, nap, kick, ask
# ---- wait at most 0.1 ms for the card to write the cell rbx points to; ends at once when it does. No timer of the system is involved:
# the processor itself watches the cell (umonitor/umwait, 12th generation and later); without that a few pauses
doze:
    push rbx
    mov eax, 7
    xor ecx, ecx
    cpuid
    pop rbx
    bt ecx, 5
    jnc few
    umonitor rbx
    cmp dword ptr [rbx], r14d
    je 1f
    rdtsc
    add eax, 290000
    adc edx, 0
    xor ecx, ecx
    umwait ecx
1:  ret
# ---- stands in for nanosleep, which this library only uses for sleeps of up to 0.05 ms while the card works
nap:
    push rbx
    mov eax, 7
    xor ecx, ecx
    cpuid
    pop rbx
    bt ecx, 5
    jnc few
    rdtsc
    add eax, 75000
    adc edx, 0
    xor ecx, ecx
    tpause ecx
    xor eax, eax
    ret
few:
    mov ecx, 24
1:  pause
    dec ecx
    jne 1b
    xor eax, eax
    ret
# ---- tell the card once more that there is work (r13: the channel), with a look at both of its windows, which also pushes out whatever is still under way
kick:
    mfence
    mov rcx, qword ptr [r13 + 0x70]
    mov eax, dword ptr [rcx + 0x88]
    mov eax, dword ptr [r13 + 0x18c]
    mov dword ptr [rcx + 0x8c], eax
    mfence
    mov eax, dword ptr [r13 + 0x188]
    mov rcx, qword ptr [r13 + 0x180]
    mov dword ptr [rcx], eax
    mov eax, dword ptr [rcx - 0x10]
    ret
