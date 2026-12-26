    .intel_syntax noprefix
    .section .code,"ax",@progbits
    .globl wait_new
# ---- in place of nvdec_wait_ampere: rdi = cell, esi = the value to come, xmm0 = when the work was handed over (ms); gives up after a second, as before
wait_new:
    cmp dword ptr [rdi], esi
    je 9f
    push rbp
    mov rbp, rsp
    push rbx
    push r13
    push r14
    push r15
    sub rsp, 16
.if HOW
    mov dword ptr [rsp], 0
    mov r13, r12                    # the channel: r12 in the decoders, rbx where a picture is fetched from the card
    mov rax, qword ptr [rbp + 8]
    and eax, 0xfff
    cmp eax, 0x574
    cmove r13, rbx
.endif
    mov rbx, rdi
    mov r14d, esi
    mulsd xmm0, qword ptr [rip + million]
    cvttsd2si r15, xmm0
    add r15, 1000000000
1:  call doze
    cmp dword ptr [rbx], r14d
    je 8f
    mov edi, 6
    call clock_ns
    cmp rax, r15
    jae 8f
.if HOW
    inc dword ptr [rsp]
    test byte ptr [rsp], 63         # about every 6 ms, and nothing yet
    jne 1b
    call kick
.if HOW > 1
    test byte ptr [rsp], 255        # about every 25 ms: have the card's own firmware answer a question, which wakes it
    jne 1b
    call ask
.endif
.endif
    jmp 1b
8:  add rsp, 16
    pop r15
    pop r14
    pop r13
    pop rbx
    pop rbp
9:  ret
