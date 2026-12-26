    .intel_syntax noprefix
    .section .code,"ax",@progbits
    .globl again
# ---- the card has answered (or the wait is over): was the picture decoded without an error? If not, the same work is handed over once more, at most TRIES times.
# HEVC (own library of the driver): rbx = decoder, r13 = the cell the card writes, r15d = the value to come
# H.264: rdx = decoder (loaded here), r14 = the cell, r15d = the value
# DEC, CELL: these registers; ANS: where the card's answer stands in the page of this picture; TRY: a free word of that page (cleared for every picture);
# a second counter, in the unused part of the cell's page, lasts as long as the session: after GIVEUP pictures that stayed bad, bad pictures are taken as they are
again:
.if HEVC
    mov eax, dword ptr [r13]
    cmp eax, r15d
    js late
    mov rcx, qword ptr [rbx + 0x1a8]
    cmp dword ptr [rcx + ANS + 0xc], 0
.else
    mov eax, dword ptr [r14]
    cmp eax, r15d
    mov rdx, qword ptr [rbp - 0x2d0]
    js late
    mov rcx, qword ptr [rdx + 0x1a8]
    cmp dword ptr [rcx + ANS + 0xc], 0
.endif
    jne bad
    cmp dword ptr [rcx + TRY], 0
    je go
    mov dword ptr [CELL + 0x800], 0         # it helped
    jmp go
bad:
    cmp dword ptr [CELL + 0x800], GIVEUP
    jae go
    cmp dword ptr [rcx + TRY], TRIES
    jb once
    inc dword ptr [CELL + 0x800]
    jmp go
once:
    inc dword ptr [rcx + TRY]
    pxor xmm0, xmm0                         # the answer is cleared, the cell goes back to the value before
    movdqu xmmword ptr [rcx + ANS], xmm0
    movdqu xmmword ptr [rcx + ANS + 0x10], xmm0
    movdqu xmmword ptr [rcx + ANS + 0x20], xmm0
    mov qword ptr [rcx + ANS + 0x30], 0
    lea eax, [r15 - 1]
    mov dword ptr [CELL], eax
    mov ecx, dword ptr [DEC + 0x1d8]        # the next place in the ring gets the same entry as the one before
    lea eax, [rcx - 1]
    and eax, 0x7fff
    mov rsi, qword ptr [DEC + 0xc8]
    mov rax, qword ptr [rsi + 8*rax]
    mov qword ptr [rsi + 8*rcx], rax
    inc ecx
    and ecx, 0x7fff
    mov dword ptr [DEC + 0x1d8], ecx
    mfence
    mov rsi, qword ptr [DEC + 0x90]
    mov dword ptr [rsi + 0x8c], ecx
    mfence
    mov eax, dword ptr [rsi + 0x8c]
    mov eax, dword ptr [DEC + 0x4c]
    mov rsi, qword ptr [DEC + 0x38]
    mov dword ptr [rsi + 0x90], eax
    jmp wait
