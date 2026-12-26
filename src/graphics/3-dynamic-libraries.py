#!/usr/bin/env python3
"""Third patch of the Metal plugin, on top of the second one (60156780...). In __TEXT file offset == vmaddr."""
import hashlib, struct, json, subprocess, sys
sys.path.insert(0, '.'); from pdis import Bin
orig = open('base.bin', 'rb').read(); b = bytearray(orig); H = bytes.fromhex; sha = lambda x: hashlib.sha256(x).hexdigest()
assert sha(orig) == '601567802769ae73621da654a7c6a71e705da91bd4a951604456e26572bc726e'
B = Bin('base.bin'); inv = {}
for a, n in B.stub.items(): inv.setdefault(n, a)
sel = {}
for n, a, z, o, *_ in B.sects:
    if n == '__objc_selrefs':
        for i in range(z // 8): sel[B.cstr(B.reb(struct.unpack_from('<Q', orig, o + 8 * i)[0]))] = a + 8 * i
name = {n: a for a, n in B.S}
def put(a, new, old, what):
    new, old = bytes(new), bytes(old); assert len(new) == len(old) and bytes(b[a:a+len(old)]) == old, what; b[a:a+len(new)] = new; print(f'{what:62s} {a:#x} +{len(new)}')
AT, END = 0x250b60, 0x251000; assert set(orig[AT:END]) == {0}
D = {'got_msgSend': inv['GOT:_objc_msgSend'], 'got_NSString': inv['GOT:_OBJC_CLASS_$_NSString'], 'sel_UTF8String': sel['UTF8String'], 'sel_stringWithUTF8String': sel['stringWithUTF8String:'], 'sel_objectAtIndexedSubscript': sel['objectAtIndexedSubscript:'],
     'exe_path': name['_nvmtl_process_exe_path'], 'c_access': inv['_access'], 'c_assoc': inv['_objc_getAssociatedObject'], 'key_file': name['_gNVMTLLibFileAssoc'], 'c_snprintf': inv['_snprintf'], 'c_strrchr': inv['_strrchr'], 'c_strstr': inv['_strstr'], 'needs_visible_link': name['_nvmtl_needs_visible_link']}
print({k: hex(v) for k, v in D.items()})
open('cave.s', 'w').write('.section .text.t,"ax"\n.globl tramp\ntramp:\n mov %r14, %rdi\n mov -0xe00(%rbp), %rsi\n call nv_where\n mov %rax, %r14\n mov %r14, -0xd50(%rbp)\n jmp back\n.hidden nv_where\n.hidden back\n')
open('cave.ld', 'w').write('ENTRY(nv_waits)\nSECTIONS { . = %#x; .text : { *(.text.a) *(.text.b) *(.text.t) *(.text*) *(.rodata*) } /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.llvm*) } }\n' % AT)
F = '-target x86_64-linux-gnu -Os -fpic -ffreestanding -fno-stack-protector -fno-asynchronous-unwind-tables -fcf-protection=none -fno-jump-tables -mno-sse -Wall'.split()
subprocess.run(['clang-18', *F, '-c', '3-dynamic-libraries.c', '-o', 'cave.o'], check=True); subprocess.run(['clang-18', '-target', 'x86_64-linux-gnu', '-c', 'cave.s', '-o', 'caves.o'], check=True)
subprocess.run(['ld.lld-18' if subprocess.run(['which', 'ld.lld-18'], capture_output=True).returncode == 0 else 'ld', '-T', 'cave.ld', '-o', 'cave.elf', 'cave.o', 'caves.o', *[f'--defsym={k}={v:#x}' for k, v in D.items()], '--defsym=back=0x1ad20'], check=True)
subprocess.run(['llvm-objcopy-18', '-O', 'binary', '-j', '.text', 'cave.elf', 'cave.bin'], check=True); code = open('cave.bin', 'rb').read()
S = {l.split()[2]: int(l.split()[0], 16) for l in subprocess.run(['llvm-nm-18', 'cave.elf'], capture_output=True, text=True).stdout.splitlines() if len(l.split()) == 3}
print('code', len(code), 'of', END - AT, {k: hex(v) for k, v in S.items() if k in ('nv_waits', 'nv_where', 'tramp')}); assert len(code) <= END - AT
put(AT, code, bytes(len(code)), 'the two additions')
rel = lambda op, a, t: H(op) + struct.pack('<i', t - (a + 5))
assert orig[0x5df41] == 0xe8 and struct.unpack_from('<i', orig, 0x5df42)[0] + 0x5df46 == D['needs_visible_link']
put(0x5df41, rel('e8', 0x5df41, S['nv_waits']), orig[0x5df41:0x5df46], 'a shader with constants waits for its dynamic library')
assert orig[0x1ad19:0x1ad20] == H('4c89b5b0f2ffff')
put(0x1ad19, rel('e9', 0x1ad19, S['tramp']) + H('6690'), orig[0x1ad19:0x1ad20], 'the library is looked for beside the app and beside the asking library')
u = orig.find(H('e0176b4dfe613b1c8bf6a5e90fa50002')); assert u > 0; put(u + 15, H('03'), H('02'), 'LC_UUID')
CS = LIMIT = 0x310ef0; t, o = struct.unpack('>II', b[CS+12:CS+20]); assert t == 0
hashoff, ident, nspec, ncode, limit = struct.unpack('>IIIII', b[CS+o+16:CS+o+36]); assert limit == LIMIT
page = lambda p: hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest()
for p in sorted({i >> 12 for i in range(LIMIT) if b[i] != orig[i]}): b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32] = page(p)
print('bad page hashes', sum(page(p) != bytes(b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32]) for p in range(ncode)))
open('new.bin', 'wb').write(b)
def edits(x, y):
    d, i = [], 0
    while i < len(y):
        if y[i] != x[i]:
            j = i
            while j < len(y) and (y[j] != x[j] or bytes(y[j:j+6]) != bytes(x[j:j+6])): j += 1
            d.append((i, bytes(x[i:j]).hex(), bytes(y[i:j]).hex())); i = j
        else: i += 1
    return d
d = edits(orig, b); json.dump({'src': sha(orig), 'dst': sha(b), 'edits': d, 'sym': S}, open('plug3.json', 'w')); print('edits', len(d), 'dst', sha(b))
