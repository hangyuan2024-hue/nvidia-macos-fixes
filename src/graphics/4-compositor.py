#!/usr/bin/env python3
"""Fourth patch of the Metal plugin: for the compositor (WindowServer).
A. memory that WindowServer may only read is taken over by the card instead of being copied at every commit
B. 8-bit two-plane video goes the way 10-bit video already goes: queued on the card, no waiting
Three results: new.bin on top of P3 (video editor's shaders), ws.bin on top of P2, ro.bin only with A on top of P2. In __TEXT file offset == vmaddr."""
import hashlib, struct, json, sys
from keystone import Ks, KS_ARCH_X86, KS_MODE_64
sys.path.insert(0, '.'); from pdis import Bin
H = bytes.fromhex; sha = lambda x: hashlib.sha256(x).hexdigest(); ks = Ks(KS_ARCH_X86, KS_MODE_64)
P2, P3 = open('base.bin', 'rb').read(), open('p3.bin', 'rb').read()
assert sha(P2) == '601567802769ae73621da654a7c6a71e705da91bd4a951604456e26572bc726e' and sha(P3) == 'dda013e3b5447a1810bf1061da8a21d369cb0d3d54381d81b594f56d9df0fcae'
B = Bin('base.bin'); inv = {}
for a, n in B.stub.items(): inv.setdefault(n, a)
name = {n: a for a, n in B.S}; sel = {}
for n, a, z, o, *_ in B.sects:
    if n == '__objc_selrefs':
        for i in range(z // 8): sel[B.cstr(B.reb(struct.unpack_from('<Q', P2, o + 8 * i)[0]))] = a + 8 * i
WS, MSG, LEN, PIXFMT = name['_g_process_is_windowserver'], inv['GOT:_objc_msgSend'], sel['length'], inv['_IOSurfaceGetPixelFormat']
PAIR10, PAIR8, IMPORT = name['_nvmtl_pair_p010_textures'], name['_nvmtl_pair_biplanar_textures'], name['_nvmtl_vk_buffer_import_host']
assert (WS, LEN, PIXFMT, PAIR10, PAIR8, IMPORT) == (0x2ca7c4, 0x270e98, 0x17f67e, 0xed40, 0xfaa0, 0x38770), [hex(x) for x in (WS, LEN, PIXFMT, PAIR10, PAIR8, IMPORT)]
def build(src, tag, uuid, video=True):
    orig = src; b = bytearray(src); END = 0x251000; at = [0x250d50]; assert set(orig[at[0]:END]) == {0}
    asm = lambda t, a: bytes(ks.asm(t, a)[0])
    def put(a, new, old, what):
        new, old = bytes(new), bytes(old); assert len(new) == len(old), (what, len(new), len(old)); assert bytes(b[a:a+len(old)]) == old, what
        b[a:a+len(new)] = new; print(f'  {what:70s} {a:#x} +{len(new)}')
    nops = lambda n: {0: b'', 1: H('90'), 2: H('6690'), 3: H('0f1f00'), 4: H('0f1f4000'), 5: H('0f1f440000'), 9: H('660f1f840000000000')}[n]
    def add(text, what, rip=()):
        """rip: names in the text ({x}) that stand for absolute addresses reached RIP-relative"""
        a = at[0]; code = b''
        # one instruction after the other, so that RIP-relative operands can be computed; labels are resolved in a second pass over the whole text
        full = text
        for k, v in rip: full = full.replace('{%s}' % k, 'rip + 0x%x' % 0x11110000)
        probe = asm(full, a)
        # replace the placeholders in order of appearance
        order = sorted(((text.find('{%s}' % k, i), k, v) for k, v in rip for i in [m for m in range(len(text)) if text.startswith('{%s}' % k, m)]))
        code = bytearray(probe); pos = 0
        for _, k, v in order:
            i = code.index(H('00001111'), pos); tail = 1 if code[i - 2:i - 1] == H('80') else 0       # cmp byte ptr [rip+x], imm8 has one byte after the displacement
            code[i:i+4] = struct.pack('<i', v - (a + i + 4 + tail)); pos = i + 4
        put(a, code, bytes(len(code)), what); at[0] = (a + len(code) + 15) & ~15; assert at[0] <= END; return a
    # ---- A. newBufferWithBytesNoCopy: r15 = the writable parts (NULL when all is writable, empty when nothing is)
    ca = add(f'''test r15, r15; je take
        cmp byte ptr [{{ws}}], 0; je copy
        cmp rbx, 0x100000; jb copy
        mov rdi, r15; mov rsi, qword ptr [{{len}}]; call qword ptr [{{msg}}]
        test rax, rax; jne copy
        take: jmp 0x383e8
        copy: jmp 0x383ff''', 'cave A: 1 MB and more, nothing of it writable -> take it over too', (('ws', WS), ('len', LEN), ('msg', MSG)))
    assert orig[0x383de:0x383ef] == H('4839cb751c') + H('4d85ff7517') + H('498d5508') + H('4c89e7'), orig[0x383de:0x383ef].hex()
    put(0x383e3, asm(f'jmp {ca:#x}', 0x383e3), orig[0x383e3:0x383e8], 'A1 newBufferWithBytesNoCopy')
    ch = add('''mov qword ptr [rbp - 0x40], 0x80
        lea rax, [{back}]; cmp rax, qword ptr [rbp + 8]; jne out
        cmp qword ptr [rbp - 8], 0; je out
        mov byte ptr [rbp - 0x3d], 0x40
        out: ret''', 'cave H: the request says "only for reading"', (('back', 0x383f7),))
    assert orig[0x389e6:0x389ee] == H('48c745c080000000') and orig[0x38770:0x38776] == H('554889e54157')
    put(0x389e6, asm(f'call {ch:#x}', 0x389e6) + nops(3), orig[0x389e6:0x389ee], 'A2 the request to the Vulkan half')
    cf = cm = cp = 0
    if video:
        # ---- B. two-plane 8-bit video ('420v', '420f') in WindowServer
        cf = add('''cmp eax, 0x78663230; je ten; cmp eax, 0x78343230; je ten
        and eax, 0xffffffef; cmp eax, 0x34323066; jne no
        mov rax, qword ptr [rbx + 0xd0]; lea ecx, [rax + 1]; cmp dword ptr [rbx + 0x3c], ecx; jne no
        jmp 0xecda
        ten: jmp 0xec9d
        no: jmp 0xec3a''', 'cave F: 8-bit video counts as video')
        assert orig[0xec8f:0xec9d] == H('3d30326678') + H('7407') + H('3d30323478') + H('759d')
        put(0xec8f, asm(f'jmp {cf:#x}', 0xec8f) + nops(9), orig[0xec8f:0xec9d], 'B1 is this a video picture?')
        cm = add(f'''test rdi, rdi; je no
        mov r14, rdi; mov r12d, esi; call {PIXFMT:#x}
        and eax, 0xffffffef; cmp eax, 0x34323066; je yes
        mov rdi, r14; mov esi, r12d; jmp 0x11f828
        yes: mov r14d, 1; jmp 0x11f8e0
        no: jmp 0x11f8d0''', 'cave M: 8-bit pictures need no mark of the decoder')
        assert orig[0x11f81f:0x11f828] == H('4885ff') + H('0f84a8000000') and orig[0x11f81b:0x11f81f] == H('4883ec10')
        put(0x11f81f, asm(f'jmp {cm:#x}', 0x11f81f) + nops(4), orig[0x11f81f:0x11f828], 'B2 may the card read the picture directly?')
        cp = add(f'''mov eax, dword ptr [rdi + 0xd0]; inc eax; cmp dword ptr [rdi + 0x3c], eax; jne ten
        jmp {PAIR8:#x}
        ten: jmp {PAIR10:#x}''', 'cave P: the two planes of an 8-bit picture find each other')
        for a in (0xe685, 0xe984):
            assert orig[a] == 0xe8 and struct.unpack_from('<i', orig, a + 1)[0] + a + 5 == PAIR10; put(a, asm(f'call {cp:#x}', a), orig[a:a+5], 'B3 pairing')
        for a, n in ((0x1041fb, 'B4 direct copy: 1, 2 or 4 bytes a texel'), (0x10204c, 'B5 copy through a snapshot: 1, 2 or 4 bytes a texel')):
            q = H('4183fa02') if a == 0x1041fb else H('4183f902'); assert orig[a:a+4] == q and orig[a+4:a+6] == H('0f85'); put(a + 5, H('87'), H('85'), n)
    u = b.find(H('e0176b4dfe613b1c8bf6a5e90fa500')); assert u > 0; put(u + 15, bytes([uuid]), b[u+15:u+16], 'LC_UUID')
    CS = LIMIT = 0x310ef0; t, o = struct.unpack('>II', b[CS+12:CS+20]); assert t == 0
    hashoff, ident, nspec, ncode, limit = struct.unpack('>IIIII', b[CS+o+16:CS+o+36]); assert limit == LIMIT
    page = lambda p: hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest()
    for p in range(ncode): b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32] = page(p)
    open(tag, 'wb').write(b); d = edits(P2, b); print(' ', tag, 'free', END - at[0], 'edits', len(d), sha(b)); return b, d, dict(A=ca, H=ch, F=cf, M=cm, P=cp)
def edits(x, y):
    d, i = [], 0
    while i < len(y):
        if y[i] != x[i]:
            j = i
            while j < len(y) and (y[j] != x[j] or bytes(y[j:j+6]) != bytes(x[j:j+6])): j += 1
            d.append((i, bytes(x[i:j]).hex(), bytes(y[i:j]).hex())); i = j
        else: i += 1
    return d
print('with the video editor part'); n = build(P3, 'new.bin', 4); print('without it'); w = build(P2, 'ws.bin', 5); print('only the big pictures'); o = build(P2, 'ro.bin', 6, False)
json.dump({'src': sha(P2), 'new': {'dst': sha(n[0]), 'edits': n[1]}, 'ws': {'dst': sha(w[0]), 'edits': w[1]}, 'ro': {'dst': sha(o[0]), 'edits': o[1]}, 'caves': n[2]}, open('plug4.json', 'w'))
