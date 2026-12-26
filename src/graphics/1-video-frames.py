#!/usr/bin/env python3
"""Patch the shipped r13 Metal plugin (NVMTLDriver). In __TEXT file offset == vmaddr."""
import hashlib, struct, json
from keystone import Ks, KS_ARCH_X86, KS_MODE_64
orig = open('NVMTL.orig','rb').read(); b = bytearray(orig); H = bytes.fromhex
assert hashlib.sha256(orig).hexdigest() == '69acef0579c288f5c80224e9f3ff6b29f7c0d61d180128716336c5bdb2a94786'
ks = Ks(KS_ARCH_X86, KS_MODE_64)
asm = lambda t, a: bytes(ks.asm(t, a)[0])
def put(a, new, old, name):
    new, old = bytes(new), bytes(old); assert len(new) == len(old), (name, len(new), len(old)); assert bytes(b[a:a+len(old)]) == old, name
    b[a:a+len(new)] = new; print(f'{name:58s} {a:#x} +{len(new)}')
def nops(n):
    out = b''
    while n: k = min(n, 9); out += {1:H('90'),2:H('6690'),3:H('0f1f00'),4:H('0f1f4000'),5:H('0f1f440000'),6:H('660f1f440000'),7:H('0f1f8000000000'),8:H('0f1f840000000000'),9:H('660f1f840000000000')}[k]; n -= k
    return out
WS, PLANES, PIXFMT = 0x2ca7c4, 0x17f684, 0x17f67e           # _g_process_is_windowserver, IOSurfaceGetPlaneCount / GetPixelFormat stubs
REFL, WRITES, RETAIN_AR, RELEASE_GOT = 0x1eff0, 0x8fe80, 0x17fb5e, 0x2516d8
CAVE, END = 0x250900, 0x251000                               # zero padding at the end of the executable segment
at = CAVE
def add(code, name):
    global at
    a = at; assert a + len(code) <= END and set(b[a:a+len(code)]) == {0}
    put(a, code, bytes(len(code)), name); at = (a + len(code) + 15) & ~15
    return a
# ---- 1. compute setTexture: a 10-bit video frame the kernel only reads is no longer reported as written
YES, NO = 0x8f3b3, 0x8f44f
def cave1(at):
    a = asm(f'cmp byte ptr [rbx + 0x378], 0; je {NO:#x}', at); p = at + len(a)
    a += H('803d') + struct.pack('<i', WS - (p + 7)) + H('00')
    q = at + len(a)
    body = lambda rel: asm(f'''
    je yes
    mov rdi, qword ptr [rbx + 0x100]; test rdi, rdi; cmove rdi, rbx
    mov rdi, qword ptr [rdi + 0xc0]; test rdi, rdi; je yes
    call {PIXFMT:#x}
    shr eax, 24; cmp eax, 0x78; jne yes
    mov rdi, qword ptr [rbx + 0x100]; test rdi, rdi; cmove rdi, rbx
    mov rdi, qword ptr [rdi + 0xc0]
    call {PLANES:#x}
    cmp rax, 2; jb yes
    mov rax, qword ptr [rbx + 0x388]; test rax, rax; je ask
    test al, 2; je no
ask:
    mov rax, qword ptr [r13 + 0x10]; test rax, rax; je yes
    mov rdi, qword ptr [rax + 0x318]; test rdi, rdi; je yes
    call {REFL:#x}
    mov rdi, rax
    call {RETAIN_AR:#x}
    test rax, rax; je yes
    mov rdi, rax
    call qword ptr [rip + {rel:#x}]
    mov rax, qword ptr [r13 + 0x10]
    mov rdi, qword ptr [rax + 0x318]
    mov rsi, r15
    call {WRITES:#x}
    test al, al; je no
yes:
    jmp {YES:#x}
no:
    jmp {NO:#x}''', q)
    probe = body(0x11111111); i = probe.index(H('ff1511111111'))
    return a + body(RELEASE_GOT - (q + i + 6))
c1 = add(cave1(at), 'cave 1: was this video frame really written?')
put(0x8f3a6, asm(f'jmp {c1:#x}', 0x8f3a6) + nops(8), orig[0x8f3a6:0x8f3b3], 'P1 compute setTexture asks cave 1')
assert orig[0x8f3a6:0x8f3ad] == H('80bb7803000000') and orig[0x8f3ad:0x8f3af] == H('0f84')
# ---- 2./3. fast upload: any readable video frame, not only one opened with exactly "shader read"
def readable(reg, ok, no, at): return asm(f'mov rax, qword ptr [{reg} + 0x388]; test rax, rax; je ok; test al, 1; je no\nok: jmp {ok:#x}\nno: jmp {no:#x}', at)
c2 = add(readable('rbx', 0xec6e, 0xec3a, at), 'cave 2: readable? (frame test)')
assert orig[0xec64:0xec6e] == H('4883bb880300000175cc')
put(0xec64, asm(f'jmp {c2:#x}', 0xec64) + nops(5), orig[0xec64:0xec6e], 'P2 frame test asks cave 2')
c3 = add(readable('r15', 0x6dc20, 0x6e267, at), 'cave 3: readable? (binding)')
assert orig[0x6dc12:0x6dc20] == H('4983bf8803000001') + H('0f85') + struct.pack('<i', 0x6e267 - 0x6dc20)
put(0x6dc12, asm(f'jmp {c3:#x}', 0x6dc12) + nops(9), orig[0x6dc12:0x6dc20], 'P3 binding asks cave 3')
# ---- 4. two wrappers of one frame opened with different usages share the image, so both may use it
assert orig[0x6dd0f:0x6dd24] == H('498b8788030000') + H('493b842488030000') + H('0f85') + struct.pack('<i', 0x6dde0 - 0x6dd24)
put(0x6dd1e, nops(6), orig[0x6dd1e:0x6dd24], 'P4 usage may differ between wrappers')
# ---- 5. the copy is byte for byte: the texel size decides, not the exact pixel format name
assert orig[0xecb5:0xecc2] == H('483993c8000000') + H('0f8578ffffff')
put(0xecbc, nops(6), orig[0xecbc:0xecc2], 'P5 texel size instead of format name')
u = orig.find(H('e0176b4dfe613b1c8bf6a5e9f525807e')); assert u > 0 and orig.find(H('e0176b4dfe613b1c8bf6a5e9f525807e'), u+1) < 0
put(u, H('e0176b4dfe613b1c8bf6a5e90fa50001'), orig[u:u+16], 'LC_UUID')
# ---- ad-hoc signature
CS = LIMIT = 0x310ef0
t, o = struct.unpack('>II', b[CS+12:CS+20]); assert t == 0
hashoff, ident, nspec, ncode, limit = struct.unpack('>IIIII', b[CS+o+16:CS+o+36]); assert limit == LIMIT
pages = sorted({i >> 12 for i in range(LIMIT) if b[i] != orig[i]})
for p in pages: b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32] = hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest()
cdlen = struct.unpack('>I', b[CS+o+4:CS+o+8])[0]
bad = sum(hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest() != bytes(b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32]) for p in range(ncode))
print('pages', [hex(p << 12) for p in pages], 'bad page hashes', bad, 'cdhash', hashlib.sha256(b[CS+o:CS+o+cdlen]).hexdigest()[:40])
open('NVMTL.new','wb').write(b)
d, i = [], 0
while i < len(b):
    if b[i] != orig[i]:
        j = i
        while j < len(b) and (b[j] != orig[j] or bytes(b[j:j+6]) != orig[j:j+6]): j += 1
        d.append((i, orig[i:j].hex(), bytes(b[i:j]).hex())); i = j
    else: i += 1
json.dump({'src': hashlib.sha256(orig).hexdigest(), 'dst': hashlib.sha256(b).hexdigest(), 'edits': d, 'caves': [c1, c2, c3]}, open('plug.json','w'))
print('edits', len(d), 'bytes', sum(len(x[1])//2 for x in d), 'dst', hashlib.sha256(b).hexdigest(), 'caves', [hex(x) for x in (c1,c2,c3)])
