    .intel_syntax noprefix
    .text
    .globl hevc_setup, h264_setup, hevc_check, local_ok, local_take, note
    .set LIMIT, 0x40000000          # NVDEC gives a picture up after this many of its clock cycles (0 = 1<<27)
    .set OLDLIMIT, 0x08000000
    .set TRIES, 3
    .set SLOTS, 2

# ---- after the HEVC picture setup is cleared: r12 = setup
hevc_setup:
    push rax
    call bzero
    mov dword ptr [r12 + 0x3c], LIMIT
    pop rax
    ret

# ---- the same for H.264: r13 = setup
h264_setup:
    push rax
    call bzero
    mov dword ptr [r13 + 0x54], LIMIT
    pop rax
    ret

# ---- references in video memory: the author's card as before; the RTX 3060 Laptop when the process itself asks for it with
# NVDEC_MAIN10_LOCAL=1 (the caller has checked the value; the driver-wide NVMTL_MAIN10_LOCAL is not enough: video memory is
# nearly full on this card while a video is being exported). ZF = yes
local_ok:
    cmp word ptr [r12 + 0x3e], 0x2206
    je 1f
    cmp word ptr [r12 + 0x3e], 0x2560
    jne 1f
    push rax
    lea rdi, [rip + s_local]
    call getenv
    pop rcx
    cmp rax, 1
    sbb eax, eax
1:  ret

# ---- up to SLOTS decoders of one process may keep them there. ZF = got one
local_take:
    mov eax, 1
    lock xadd dword ptr [rip + in_use], eax
    cmp eax, SLOTS
    jb 1f
    lock dec dword ptr [rip + in_use]
    or al, 1
    ret
1:  xor eax, eax
    ret

# ---- the engine has answered, or a second has passed: rbx = decoder, r12 = channel, r13 = semaphore, r14d = its value; r15 is free
hevc_check:
    xor r15d, r15d
    cmp dword ptr [r13], r14d
    je .Lcheck
.Lwait:
    mov rdi, r12
    call chan_error
    test eax, eax
    jne no_completion
    call wait1
    je 1f
    call wait1
1:  call now_ms
    subsd xmm0, qword ptr [rbp - 0xf8]
    movsd qword ptr [rbx + 0x6ad08], xmm0   # engine_ms: everything together
    cmp dword ptr [r13], r14d
    jne no_completion
.Lcheck:
    mov rax, qword ptr [rbx + 0x468]        # status
    cmp dword ptr [rax + 0xc], 0            # error_status
    jne .Lbad
    test r15d, r15d
    jne .Lgood
    # no error reported: did it count every 8x8 block? asked for the first picture and when the one before counted exactly all
    mov rcx, qword ptr [rbx + 0x1e8]        # setup
    movzx edx, word ptr [rcx + 0x58]
    movzx ecx, word ptr [rcx + 0x5a]
    imul edx, ecx
    shr edx, 6
    mov ecx, dword ptr [rbx + 0x6ad00]
    test ecx, ecx
    je 1f
    cmp edx, ecx
    jne .Lgood
1:  mov ecx, dword ptr [rax + 0x10]
    add ecx, dword ptr [rax + 0x14]
    cmp ecx, edx
    jae .Lgood
.Lbad:
    lea rsi, [rip + fmt_bad]
    call note
    cmp r15d, TRIES
    jae .Ldone
    inc r15d
    # decode the same picture again: the same commands, a cleared status, a semaphore that is not there yet
    mov rax, qword ptr [rbx + 0x468]
    pxor xmm0, xmm0
    movdqu xmmword ptr [rax], xmm0
    movdqu xmmword ptr [rax + 0x10], xmm0
    movdqu xmmword ptr [rax + 0x20], xmm0
    mov qword ptr [rax + 0x30], 0
    lea ecx, [r14 - 1]
    mov dword ptr [r13], ecx
    mov eax, dword ptr [r12 + 0x18c]        # gpPut
    test eax, eax
    jne 1f
    mov eax, dword ptr [r12 + 0x190]        # entries
1:  dec eax
    mov rcx, qword ptr [r12 + 0xc0]         # gpfifo
    mov edx, dword ptr [rcx + 8*rax]
    and edx, 0xfffffffc
    movzx ecx, byte ptr [rcx + 8*rax + 4]
    shl rcx, 32
    or rdx, rcx                             # where the last commands are, for the GPU
    sub rdx, qword ptr [r12 + 0x118]        # push.gpu
    add rdx, qword ptr [r12 + 0x110]        # push.cpu
    mov qword ptr [r12 + 0x1a0], rdx        # segStart
    mov rdi, r12
    call chan_submit
    jmp .Lwait
.Lgood:
    lea rsi, [rip + fmt_ok]
    test r15d, r15d
    jne 2f
    cmp dword ptr [rax + 8], OLDLIMIT
    jb .Ldone
    lea rsi, [rip + fmt_long]
2:  call note
.Ldone:
    mov rax, qword ptr [rbx + 0x468]
    jmp resume

# ---- wait up to one more second. ZF = it is there
wait1:
    push rax
    call now_ms
    mov rdi, r13
    mov esi, r14d
    call wait_ampere
    pop rax
    cmp dword ptr [r13], r14d
    ret

# ---- one line in the log, if there is one: rsi = format
note:
    cmp byte ptr [rip + gDLog], 1
    jne 3f
    mov rdi, qword ptr [rip + gDLogF]
    test rdi, rdi
    je 3f
    mov rax, qword ptr [rbx + 0x468]
    mov r11d, dword ptr [rax + 0x10]
    add r11d, dword ptr [rax + 0x14]
    mov r10d, dword ptr [rax + 8]
    push rdi
    push r11                                # blocks
    push r10                                # cycles
    mov edx, r15d
    mov ecx, dword ptr [rbp - 0x100]        # POC
    mov r8d, dword ptr [rax + 0xc]
    mov r9d, dword ptr [rax + 0x2c]         # error CTB
    xor eax, eax
    call fprintf
    pop rcx
    pop rcx
    pop rdi
    jmp fflush
3:  ret

fmt_bad:  .asciz "nvdecvt: HEVC-BAD try %d POC %d status 0x%x ctb 0x%x cycles %u blocks %u\n"
fmt_ok:   .asciz "nvdecvt: HEVC-REDONE try %d POC %d status 0x%x ctb 0x%x cycles %u blocks %u\n"
fmt_long: .asciz "nvdecvt: HEVC-LONG try %d POC %d status 0x%x ctb 0x%x cycles %u blocks %u\n"
