#!/usr/bin/env python3
"""Put the rate control into the two encoder libraries, into the room of a test routine that nothing calls. In __TEXT file offset == vmaddr."""
import hashlib, struct, json, subprocess, sys
import os; DRIVER = os.environ['DRIVER']   # the folder pkgroot of GeekAudio 3.4.1 revision 13
sys.path.insert(0, '.'); from vdis import Bin
sha = lambda x: hashlib.sha256(x).hexdigest(); D0 = DRIVER + '/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/'
SRC = {('h264', '_ga10x'): '92985c52', ('hevc', '_ga10x'): '7dc75f56', ('h264', '_tu10x'): '5c8beff5', ('hevc', '_tu10x'): 'd6f1587e', ('h264', ''): 'fb0cd530', ('hevc', ''): '3d8da379'}
W = dict(new=0x8a2, set=0xa8f); P = {'h264': dict(W, qp=0x1487, enc=0x14ce, done=0x1523, end=0xea8, dead=0x30, encode='_nve264_encode', avcc='_to_avcc', close='_nve264_close', room=(0x1d00, 0x2fc0), size=0xa3f0), 'hevc': dict(W, qp=0x157b, enc=0x15b9, done=0x160e, end=None, dead=0x34, encode='_nve265_encode', avcc='_to_avcc', close='_nve265_close', room=(0x1e00, 0x30c0), size=0xc3e0)}
def build(k, gen):
    p = dict(P[k]); f = f'{D0}libnvenc_{k}{gen}.dylib'; orig = open(f, 'rb').read(); b = bytearray(orig); assert sha(orig).startswith(SRC[k, gen]); B = Bin(f); inv = {n: a for a, n in B.stub.items()}; F = {}
    for a, n in B.S: F.setdefault(n, a)
    target = lambda a: struct.unpack_from('<i', orig, a + 1)[0] + a + 5
    lo, hi = p['room']; assert F['_enctest_main'] == lo and [a for a, n in sorted(B.S) if a > lo][0] >= hi
    t0 = [x for x in B.sects if x[0] == '__text'][0]; code_end = t0[1] + t0[2]
    assert not [a for a in range(0x800, code_end) if orig[a] in (0xe8, 0xe9) and lo <= target(a) < hi and not lo <= a < hi], 'somebody calls the test routine'
    if p['end'] is None: c = [a for a in range(F['_teardown'], F['_teardown'] + 0xe0) if orig[a] == 0xe8 and target(a) == F[p['close']]]; assert len(c) == 1; p['end'] = c[0]
    C = {'lock': '_pthread_mutex_lock', 'mutex_init': '_pthread_mutex_init', 'bzero': '___bzero', 'typeid': '_CFGetTypeID', 'num_id': '_CFNumberGetTypeID', 'bool_id': '_CFBooleanGetTypeID', 'str_id': '_CFStringGetTypeID', 'num': '_CFNumberGetValue', 'bool': '_CFBooleanGetValue', 'cstr': '_CFStringGetCStringPtr', 'equal': '_CFEqual', 'array': '_CFArrayCreate',
         'count': '_CFArrayGetCount', 'at': '_CFArrayGetValueAtIndex', 'release': '_CFRelease', 'snprintf': '_snprintf', 'fprintf': '_fprintf', 'getenv': '_getenv', 'fopen': '_fopen', 'fclose': '_fclose', 'getpid': '_getpid', 'clock': '_clock_gettime', 'bpr': '_CVPixelBufferGetBytesPerRowOfPlane'}
    D = {'c_' + a: inv[n] for a, n in C.items()}; D.update({'g_' + a: inv['GOT:_kVTCompressionPropertyKey_' + n] for a, n in (('avg', 'AverageBitRate'), ('limit', 'DataRateLimits'), ('rt', 'RealTime'), ('quality', 'Quality'))}); D.update(to_avcc=F[p['avcc']], engine_close=F[p['close']], engine_encode=F[p['encode']])
    assert target(p['new']) == D['c_mutex_init'] and target(p['set']) == D['c_lock'] and target(p['qp']) == D['c_bpr'] and target(p['enc']) == D['engine_encode'] and target(p['done']) == D['to_avcc'] and target(p['end']) == D['engine_close'] and all(orig[p[x]] == 0xe8 for x in ('new', 'set', 'qp', 'enc', 'done', 'end'))
    open('t.s', 'w').write('.section .text.a,"ax"\n xor %eax, %eax\n ret\n.balign 16\n.globl t_set, t_qp, t_enc, t_done, t_end\n'
        't_set:\n mov %r14, %rsi\n mov %r12, %rdx\n jmp rc_set\n'
        't_qp:\n push %rbx\n call c_bpr\n mov %rax, %rbx\n mov %r14, %rdi\n lea 0x10(%rbp), %rsi\n lea 0x28(%rbp), %rdx\n call rc_qp\n mov %rbx, %rax\n pop %rbx\n ret\n'
        't_enc:\n push %rbp\n mov %rsp, %rbp\n push %rbx\n push %r12\n push %r13\n push %r15\n sub $0x80, %rsp\n mov %rdi, 0x40(%rsp)\n mov %rsi, 0x48(%rsp)\n mov %rdx, 0x50(%rsp)\n mov %rcx, 0x58(%rsp)\n mov %r8, 0x60(%rsp)\n mov %r9, 0x68(%rsp)\n xor %r12d, %r12d\n'
        '1:\n' + ''.join(f' mov {0x10 + 8*i:#x}(%rbp), %rax\n mov %rax, {8*i:#x}(%rsp)\n' for i in range(8)) + ' mov 0x40(%rsp), %rdi\n mov 0x48(%rsp), %rsi\n mov 0x50(%rsp), %rdx\n mov 0x58(%rsp), %rcx\n mov 0x60(%rsp), %r8\n mov 0x68(%rsp), %r9\n call engine_encode\n test %eax, %eax\n je 2f\n'
        ' mov %r14, %rdi\n mov %r12d, %esi\n call rc_again\n test %eax, %eax\n js 3f\n mov %rax, 0x68(%rsp)\n inc %r12d\n jmp 1b\n3:\n mov $-1, %eax\n2:\n add $0x80, %rsp\n pop %r15\n pop %r13\n pop %r12\n pop %rbx\n pop %rbp\n ret\n'
        't_done:\n push %rdi\n push %rsi\n push %rdx\n mov %rdx, %rsi\n mov -0x2c(%rbp), %edx\n call rc_done\n pop %rdx\n pop %rsi\n pop %rdi\n jmp to_avcc\n'
        't_end:\n push %rdi\n mov %rbx, %rdi\n call rc_log\n pop %rdi\n jmp engine_close\n' + ''.join(f'.hidden {x}\n' for x in ('rc_set', 'rc_qp', 'rc_again', 'rc_done', 'rc_log', 'c_bpr', 'to_avcc', 'engine_close', 'engine_encode')))
    open('t.ld', 'w').write('SECTIONS { . = %#x; .text : { *(.text.a) *(.text*) *(.rodata*) } /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.llvm*) } }\n' % lo)
    subprocess.run(['clang-18', *'-target x86_64-linux-gnu -Os -fpic -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fcf-protection=none -fno-jump-tables -msse4.1 -Wall -Wno-misleading-indentation'.split(), f'-DNAME="{k}"', f'-DDEAD={p["dead"]}', '-c', 'rate.c', '-o', 't.o'], check=True); subprocess.run(['clang-18', '-target', 'x86_64-linux-gnu', '-c', 't.s', '-o', 'ts.o'], check=True)
    subprocess.run(['ld.lld-18' if not subprocess.run(['which', 'ld.lld-18'], capture_output=True).returncode else 'ld', '-T', 't.ld', '-o', f'{k}.elf', 'ts.o', 't.o', *[f'--defsym={a}={v:#x}' for a, v in D.items()]], check=True); subprocess.run(['llvm-objcopy-18', '-O', 'binary', '-j', '.text', f'{k}.elf', 't.bin'], check=True)
    code = open('t.bin', 'rb').read(); S = {l.split()[2]: int(l.split()[0], 16) for l in subprocess.run(['llvm-nm-18', f'{k}.elf'], capture_output=True, text=True).stdout.splitlines() if len(l.split()) == 3}; assert len(code) <= hi - lo, len(code)
    b[lo:hi] = code + b'\xcc' * (hi - lo - len(code))
    for where, to in (('new', 'rc_new'), ('set', 't_set'), ('qp', 't_qp'), ('enc', 't_enc'), ('done', 't_done'), ('end', 't_end')): struct.pack_into('<i', b, p[where] + 1, S[to] - p[where] - 5)
    n = [int(x, 0) for x in subprocess.run(['clang-18', '-target', 'x86_64-linux-gnu', '-ffreestanding', '-DNAME="x"', '-DDEAD=0', '-x', 'c', '-S', '-emit-llvm', '-o', '-', '-'], input=open('rate.c').read() + '\nconst unsigned long total = sizeof(S);', capture_output=True, text=True).stdout.split('@total')[1].split('i64 ')[1].split(',')[:1]][0]
    assert struct.unpack_from('<Q', orig, p['size'])[0] == 0xa0; struct.pack_into('<Q', b, p['size'], n)
    nc, o = struct.unpack_from('<I', orig, 16)[0], 32
    for _ in range(nc):
        c, z = struct.unpack_from('<II', orig, o)
        if c == 0x1d: cs = struct.unpack_from('<I', orig, o + 8)[0]
        if c == 0x1b: b[o + 8 + 15] ^= 0x5a   # a different UUID for a different program
        o += z
    blobs = struct.unpack_from('>I', orig, cs + 8)[0]; done = 0
    for i in range(blobs):
        t, x = struct.unpack_from('>II', orig, cs + 12 + 8 * i)
        if struct.unpack_from('>I', orig, cs + x)[0] != 0xfade0c02: continue
        hashoff, ident, nspec, ncode, limit = struct.unpack_from('>5I', orig, cs + x + 16); hs, ht, _, ps = struct.unpack_from('>4B', orig, cs + x + 36); assert limit == cs and hs == 32 and ht == 2, (hs, ht); ps = 1 << ps
        for g in range(ncode): h = hashlib.sha256(b[g * ps:min((g + 1) * ps, limit)]).digest(); q = cs + x + hashoff + hs * g; (hashlib.sha256(orig[g * ps:min((g + 1) * ps, limit)]).digest() == orig[q:q+hs]) or print('page', g, 'was already wrong'); b[q:q+hs] = h
        done += 1
    assert done == 1, done
    out = f'libnvenc_{k}{gen}.dylib'; open(out, 'wb').write(b); d, i = [], 0
    while i < len(b):
        if b[i] != orig[i]:
            j = i
            while j < len(b) and b[j:j+12] != orig[j:j+12]: j += 1
            d.append((i, orig[i:j].hex(), bytes(b[i:j]).hex())); i = j
        else: i += 1
    t = bytearray(orig)
    for a, x, y in d: assert t[a:a+len(x)//2] == bytes.fromhex(x) and len(x) == len(y); t[a:a+len(y)//2] = bytes.fromhex(y)
    assert t == b; print(k, 'code', len(code), 'of', hi - lo, 'session', hex(n), 'edits', len(d), sha(b)); return dict(src=sha(orig), dst=sha(b), edits=d, sym={x: S[x] for x in S if x.startswith(('rc_', 't_'))})
R = {k + g: build(k, g) for g in ('_ga10x', '_tu10x', '') for k in P}; json.dump(R, open('rate.json', 'w'))
