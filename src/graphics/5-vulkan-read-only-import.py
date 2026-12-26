#!/usr/bin/env python3
"""Patch of libvulkan_nouveau.dylib (r13): memory that a program may only read can be taken over too, when the Metal half asks for it.
The request is bit 30 of VkImportMemoryHostPointerInfoEXT.handleType; without it nothing changes. In __TEXT file offset == vmaddr."""
import hashlib, struct, json
from keystone import Ks, KS_ARCH_X86, KS_MODE_64
orig = open('base.dylib', 'rb').read(); b = bytearray(orig); H = bytes.fromhex; sha = lambda x: hashlib.sha256(x).hexdigest()
assert sha(orig).startswith('5734f5e73e2623a8'), sha(orig)
ks = Ks(KS_ARCH_X86, KS_MODE_64); asm = lambda t, a: bytes(ks.asm(t, a)[0])
def put(a, new, old, name):
    new, old = bytes(new), bytes(old); assert len(new) == len(old), (name, len(new), len(old)); assert bytes(b[a:a+len(old)]) == old, name
    b[a:a+len(new)] = new; print(f'{name:66s} {a:#x} +{len(new)}')
def nops(n): return {0: b'', 1: H('90'), 2: H('6690'), 3: H('0f1f00')}[n]
END, at = 0x1076000, 0x1075280; assert set(orig[0x1075240:END]) == {0}
def add(text, name):
    global at
    a = at; code = asm(text, a); put(a, code, bytes(len(code)), name); at = (a + len(code) + 15) & ~15; return a
IMPORT = 0x132750                                             # nvkmd_dev_import_host_mem(dev, log, pointer, size, flags, &mem)
# 1. vkAllocateMemory passes the wish on: bit 31 of the memory flags
c1 = add(f'test dword ptr [rbx + 0x10], 0x40000000; je go; or r8d, 0x80000000; go: jmp {IMPORT:#x}', 'cave 1: the wish goes along with the flags')
assert orig[0x1110bf:0x1110c3] == H('4589f0') + b'\xe8' and struct.unpack_from('<i', orig, 0x1110c3)[0] + 0x1110c7 == IMPORT
put(0x1110c2, asm(f'call {c1:#x}', 0x1110c2), orig[0x1110c2:0x1110c7], 'P1 vkAllocateMemory')
# 2. such memory gets a handle of its own kind (0x5ec...), so that every later mapping knows it
c2 = add('or r15d, 0x5eb00000; test byte ptr [rbp - 0x29], 0x80; je no; xor r15d, 0x00700000; no: ret', 'cave 2: handle 0x5ec... for memory that is only read')
assert orig[0x139ab9:0x139ac0] == H('4181cf0000b05e')
put(0x139ab9, asm(f'call {c2:#x}', 0x139ab9) + nops(2), orig[0x139ab9:0x139ac0], 'P2 the handle')
# 3. NVOS02_FLAGS_ALLOC_USER_READ_ONLY
c3 = add('mov r8d, 0x40001010; test byte ptr [rbp - 0x29], 0x80; je no; or r8d, 0x200000; no: ret', 'cave 3: pinned for reading only')
assert orig[0x139ad8:0x139ade] == H('41b810100040')
put(0x139ad8, asm(f'call {c3:#x}', 0x139ad8) + nops(1), orig[0x139ad8:0x139ade], 'P3 the pin')
# 4. the wish does not stay in the flags of the memory object
assert orig[0x139b39:0x139b3f] == H('81e230ffffff')
put(0x139b39, H('81e230ffff7f'), orig[0x139b39:0x139b3f], 'P4 flags kept without the wish')
# 5. NVOS46_FLAGS_ACCESS_READ_ONLY when such memory gets its address on the card
c4 = add('shl r13d, 4; or r13d, 8; mov rax, qword ptr [rbp - 0x70]; mov eax, dword ptr [rax + 0xe0]; shr eax, 20; cmp eax, 0x5ec; jne no; or r13d, 1; no: ret', 'cave 4: mapped for reading only')
assert orig[0x13c79e:0x13c7a6] == H('41c1e504') + H('4183cd08') and orig[0x13c7a6:0x13c7b1] == H('488b4590') + H('448bb8e0000000')
put(0x13c79e, asm(f'call {c4:#x}', 0x13c79e) + nops(3), orig[0x13c79e:0x13c7a6], 'P5 the mapping')
# LC_UUID stays: it is the build id that the shader caches of every program are filed under
CS = LIMIT = 0x1327ec0; t, o = struct.unpack('>II', b[CS+12:CS+20]); assert t == 0
hashoff, ident, nspec, ncode, limit = struct.unpack('>IIIII', b[CS+o+16:CS+o+36]); assert limit == LIMIT
page = lambda p: hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest()
for p in sorted({i >> 12 for i in range(LIMIT) if b[i] != orig[i]}): b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32] = page(p)
print('bad page hashes', sum(page(p) != bytes(b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32]) for p in range(ncode)), 'free', END - at)
open('new.dylib', 'wb').write(b)
def edits(x, y):
    d, i = [], 0
    while i < len(y):
        if y[i] != x[i]:
            j = i
            while j < len(y) and (y[j] != x[j] or bytes(y[j:j+6]) != bytes(x[j:j+6])): j += 1
            d.append((i, bytes(x[i:j]).hex(), bytes(y[i:j]).hex())); i = j
        else: i += 1
    return d
d = edits(orig, b); json.dump({'src': sha(orig), 'dst': sha(b), 'edits': d, 'caves': [c1, c2, c3, c4]}, open('vk.json', 'w'))
print('edits', len(d), 'dst', sha(b))
