#!/usr/bin/env python3
"""Second patch of the Metal plugin, on top of the first one (20958bac...). In __TEXT file offset == vmaddr."""
import hashlib, struct, json
from keystone import Ks, KS_ARCH_X86, KS_MODE_64
orig = open('base.bin', 'rb').read(); b = bytearray(orig); H = bytes.fromhex; sha = lambda x: hashlib.sha256(x).hexdigest()
assert sha(orig) == '20958bac2ae9903211ddfd903b3ab62cfc5814c92e605df7db9a8b95a42b3124'
ks = Ks(KS_ARCH_X86, KS_MODE_64); asm = lambda t, a: bytes(ks.asm(t, a)[0])
def put(a, new, old, name):
    new, old = bytes(new), bytes(old); assert len(new) == len(old), (name, len(new), len(old)); assert bytes(b[a:a+len(old)]) == old, name
    b[a:a+len(new)] = new; print(f'{name:62s} {a:#x} +{len(new)}')
def nops(n):
    out = b''
    while n: k = min(n, 9); out += {1:H('90'),2:H('6690'),3:H('0f1f00'),4:H('0f1f4000'),5:H('0f1f440000'),6:H('660f1f440000'),7:H('0f1f8000000000'),8:H('0f1f840000000000'),9:H('660f1f840000000000')}[k]; n -= k
    return out
END = 0x251000; at = 0x250a10; assert set(b[at:END]) == {0}
def add(code, name):
    global at
    a = at; assert a + len(code) <= END and set(b[a:a+len(code)]) == {0}, name
    put(a, code, bytes(len(code)), name); at = (a + len(code) + 15) & ~15; return a
# ---- 6. a native game gets its own settings: load libnvgame.dylib before the settings file is read (never in a program of macOS itself)
EXE, DLOPEN, DLSYM = 0x2e6b0, None, None
import sys; sys.path.insert(0, '.')
from pdis import Bin
B = Bin('base.bin'); inv = {v: k for k, v in B.stub.items()}; DLOPEN, DLSYM = inv['_dlopen'], inv['_dlsym']
MISS, CONFSTR, RSTR = 0x2cb330, 0x28e0 + 7 + 0x21ad29, 0x28e7 + 7 + 0x2180c3
assert B.cstr(CONFSTR) == '/Library/GPUBundles/nvmtl/nvrm610.conf' and B.cstr(RSTR) == 'r' and B.at(EXE) == '_nvmtl_process_exe_path' and B.at(MISS) == '_gSpvMiss'
p1 = add(b'/Library/GPUBundles/nvmtl/libnvgame.dylib\0', 'name of the game library'); p2 = add(b'nvgame_settle\0', 'its entry')
lea = lambda reg, target, a: {'rdi': H('488d3d'), 'rsi': H('488d35'), 'rdx': H('488d15')}[reg] + struct.pack('<i', target - (a + 7))
def cave6(a):
    c = b''; fix = []
    def e(t): nonlocal c; c += asm(t, a + len(c))
    def l(reg, target): nonlocal c; c += lea(reg, target, a + len(c))
    def out(cc): nonlocal c; c += H({'e': '0f84', 'ne': '0f85'}[cc]) + bytes(4); fix.append(len(c))
    e(f'call {EXE:#x}'); e('mov rcx, qword ptr [rax]'); e('movabs rdx, 0x2f6d65747379532f'); e('cmp rcx, rdx'); out('e')        # "/System/"
    e('cmp ecx, 0x7273752f'); out('e'); e('cmp byte ptr [rax], 0x2f'); out('ne')                                                    # "/usr", not a path
    e('mov rcx, qword ptr [rbp - 0x1dc8]'); e('test rcx, rcx'); out('e')
    l('rdi', p1); e('mov esi, 5'); e(f'call {DLOPEN:#x}'); e('test rax, rax'); out('e')
    e('mov rdi, rax'); l('rsi', p2); e(f'call {DLSYM:#x}'); e('test rax, rax'); out('e')
    e('mov rdi, qword ptr [rbp - 0x1dc8]'); e('lea rsi, [rbp - 0x1530]'); l('rdx', MISS); e('call rax')
    end = len(c); l('rdi', CONFSTR); l('rsi', RSTR); e(f'jmp {0x28ee:#x}'); c = bytearray(c)
    for f in fix: c[f-4:f] = struct.pack('<i', end - f)
    return bytes(c)
c6 = add(cave6(at), 'cave 6: settings for native games')
assert orig[0x28e0:0x28e3] == H('488d3d') and orig[0x28e7:0x28ea] == H('488d35') and orig[0x28ee] == 0xe8
put(0x28e0, asm(f'jmp {c6:#x}', 0x28e0) + nops(9), orig[0x28e0:0x28ee], 'P6 before the settings file is opened')
# ---- 7. background translation takes every shader of a library, not the first 64
assert orig[0x13b9e:0x13ba5] == H('833de799400040') and orig[0x13bac:0x13bb2] == H('0f8d59010000')
put(0x13bac, nops(6), orig[0x13bac:0x13bb2], 'P7 no limit on queued shaders')
# ---- 8. a frame whose drawable presents itself (MoltenVK and others) gets its display copy recorded with the frame too
FAIL, GO, COUNTSEL, ANYSEL, MSGSEND, RETAIN_AR = 0xa2323, 0xa2237, None, 0xa22dc + 7 + 0x1d0545, 0xa2241 + 6 + 0x1af451, 0x17fb5e
assert orig[0xa2221:0xa2237] == H('4d85f6') + H('0f84f9000000') + H('83bb482a000001') + H('0f85ec000000')
def cave8(a):
    c = b''; fix = {}; lab = {}
    def e(t): nonlocal c; c += asm(t, a + len(c))
    def rip(op, target): nonlocal c; c += H(op) + struct.pack('<i', target - (a + len(c) + len(H(op)) + 4))
    e('test r14, r14'); c += H('740e'); e('cmp dword ptr [rbx + 0x2a48], 1'); e(f'jne {FAIL:#x}') ; k = len(c); e(f'jmp {GO:#x}')
    n = len(c); c = c[:4] + bytes([n - 5]) + c[5:]
    e('cmp dword ptr [rbx + 0x2a48], 0'); e(f'jne {FAIL:#x}')
    e('mov rdi, qword ptr [r12 + 0x29d0]'); e('mov rsi, r13'); rip('ff15', MSGSEND); e('cmp rax, 1'); e(f'jne {FAIL:#x}')
    e('mov rdi, qword ptr [r12 + 0x29d0]'); rip('488b35', ANYSEL); rip('ff15', MSGSEND)
    e('mov rdi, rax'); e(f'call {RETAIN_AR:#x}'); e('mov r14, rax'); e('test r14, r14'); e(f'je {FAIL:#x}'); e(f'jmp {GO:#x}')
    return c
c8 = add(cave8(at), 'cave 8: the only picture this frame wrote')
put(0xa2221, asm(f'jmp {c8:#x}', 0xa2221) + nops(17), orig[0xa2221:0xa2237], 'P8 which picture is presented')
assert orig[0xa7e50:0xa7e69] == H('80b8192a000000') + H('7410') + H('488b85e8fdffff') + H('483b98f8290000') + H('7417')
put(0xa7e67, H('eb'), H('74'), 'P9 a recorded copy is never made twice')
u = orig.find(H('e0176b4dfe613b1c8bf6a5e90fa50001')); assert u > 0 and orig.find(H('e0176b4dfe613b1c8bf6a5e90fa50001'), u + 1) < 0
put(u + 15, H('02'), H('01'), 'LC_UUID')
# ---- ad-hoc signature
CS = LIMIT = 0x310ef0; t, o = struct.unpack('>II', b[CS+12:CS+20]); assert t == 0
hashoff, ident, nspec, ncode, limit = struct.unpack('>IIIII', b[CS+o+16:CS+o+36]); assert limit == LIMIT
page = lambda p: hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest()
for p in sorted({i >> 12 for i in range(LIMIT) if b[i] != orig[i]}): b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32] = page(p)
print('bad page hashes', sum(page(p) != bytes(b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32]) for p in range(ncode)), 'free', END - at)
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
first = open('NVMTL.orig', 'rb').read(); d2, d1 = edits(orig, b), edits(first, b)
json.dump({'src': sha(orig), 'first': sha(first), 'dst': sha(b), 'edits': d2, 'edits_first': d1, 'caves': {'c6': c6, 'c8': c8}}, open('plug2.json', 'w'))
print('edits', len(d2), len(d1), 'dst', sha(b), hex(c6), hex(c8))
