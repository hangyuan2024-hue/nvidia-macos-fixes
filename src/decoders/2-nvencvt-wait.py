#!/usr/bin/env python3
"""The decoder library waits without the system's timers. On top of nvfix3's version (43f9404a). In __TEXT file offset == vmaddr."""
import hashlib, json, struct, subprocess
H = bytes.fromhex; sha = lambda x: hashlib.sha256(x).hexdigest(); orig = open('enc.new', 'rb').read(); assert sha(orig) == '43f9404a2741c472a29b2ef9dfdb4e443e6f3091b2fd9c8351b3034a5d57b08a'
CAVE, END, WAIT, WEND, STUB, L264, E264 = 0x7cf40, 0x7d000, 0x424f0, 0x425ac, 0x6a064, 0x2d75a, 0x2d7ec
assert set(orig[0x7cf32:END]) == {0} and orig[WEND:WEND+4] == H('0f1f4000') and orig[WAIT:WAIT+6] == H('8b0739f0742a') and orig[STUB:STUB+2] == H('ff25') and orig[L264-6:L264+4] == H('0f84f5000000f20f1005') and orig[E264-2:E264+3] == H('ebda4c89fb')
SUB, SEND = 0x2bbe1, 0x2bc0d; assert orig[SUB:SEND+3] == H('f0834c24c000' '8b878c010000' '488b4f70' '89818c000000' 'f0834c24c000' '8b8788010000' '488b8f80010000' '8901' '5d' '31c0' 'c3') and orig[SUB-13:SUB] == H('89978c010000' '48898fa0010000') and orig[0x2bb7a:0x2bb80] == H('0f848d000000')
million = 0x42529 + 0x27c47; assert struct.unpack_from('<d', orig, million)[0] == 1e6
def build(src, at, syms, *defs):
    subprocess.run(['clang-18', '-target', 'x86_64-elf', '-mwaitpkg', *[f'-Wa,-defsym,{d}' for d in defs], '-c', src + '.s', '-o', src + '.o'], check=True)
    subprocess.run(['ld.lld-18', f'--section-start=.code={at:#x}', '-e', '0', *[f'--defsym={k}={v:#x}' for k, v in syms.items()], src + '.o', '-o', src + '.elf'], check=True); subprocess.run(['llvm-objcopy-18', '-O', 'binary', '-j', '.code', src + '.elf', src + '.bin'], check=True)
    where = [l.split() for l in subprocess.run(['llvm-readelf-18', '-SW', src + '.elf'], check=True, capture_output=True, text=True).stdout.splitlines() if ' .code ' in l][0]; assert int(where[where.index('PROGBITS') + 1], 16) == at, where
    return open(src + '.bin', 'rb').read(), {l.split()[2]: int(l.split()[0], 16) for l in subprocess.run(['llvm-nm-18', src + '.elf'], check=True, capture_output=True, text=True).stdout.splitlines() if len(l.split()) == 3}
def make(how, tag):
    b = bytearray(orig); put = {}
    def place(at, end, code): assert at + len(code) <= end, (tag, hex(at), len(code), end - at); b[at:end] = code + b'\xcc' * (end - at - len(code)); put[hex(at)] = f'{len(code)}/{end - at}'
    cave, s = build('wait', CAVE, {}); place(CAVE, END, cave); h, t = build('h264', L264, dict(wait_new=WAIT, back264=0x2d84f, rm_ctrl=0x55df0)); place(L264, E264, h)
    main, _ = build('main', WAIT, dict(doze=s['doze'], kick=s['kick'], ask=t['ask'], clock_ns=0x69f9e, million=million), f'HOW={how}'); place(WAIT, WEND, main); b[STUB:STUB+6] = b'\xe9' + struct.pack('<i', s['nap'] - (STUB + 5)) + b'\x90'
    if how: sub, _ = build('submit', SUB, {}); place(SUB, SEND, sub)   # the hand-over itself: look back before ringing
    o = 32
    for _ in range(struct.unpack_from('<I', orig, 16)[0]):
        c, z = struct.unpack_from('<II', orig, o)
        if c == 0x1b: uo = o + 8
        if c == 0x1d: CS, CSN = struct.unpack_from('<II', orig, o + 8)
        o += z
    b[uo:uo+16] = orig[uo:uo+12] + H(f'0fa5000{7 + how}'); magic, length, count = struct.unpack('>III', orig[CS:CS+12]); assert magic == 0xfade0cc0
    for k in range(count):
        ty, q = struct.unpack('>II', orig[CS+12+8*k:CS+20+8*k])
        if struct.unpack('>I', orig[CS+q:CS+q+4])[0] == 0xfade0c02: cdlen, ver, flags, hashoff, ident, nspec, ncode, limit = struct.unpack('>8I', orig[CS+q+4:CS+q+36]); assert tuple(orig[CS+q+36:CS+q+40]) == (32, 2, orig[CS+q+38], 12) and limit == CS; CD = CS + q
    page = lambda buf, p: hashlib.sha256(bytes(buf[p << 12:min((p + 1) << 12, limit)])).digest(); assert all(page(orig, p) == orig[CD+hashoff+32*p:CD+hashoff+32*p+32] for p in range(ncode)), 'the original does not verify'
    for p in sorted({i >> 12 for i in range(limit) if b[i] != orig[i]}): b[CD+hashoff+32*p:CD+hashoff+32*p+32] = page(b, p)
    assert all(page(b, p) == bytes(b[CD+hashoff+32*p:CD+hashoff+32*p+32]) for p in range(ncode)); d, i = [], 0
    while i < len(b):
        if b[i] != orig[i]:
            j = i
            while j < len(b) and bytes(b[j:j+8]) != orig[j:j+8]: j += 1
            d.append((i, orig[i:j].hex(), bytes(b[i:j]).hex())); i = j
        else: i += 1
    open(f'dec_{tag}.bin', 'wb').write(b); json.dump({'src': sha(orig), 'dst': sha(bytes(b)), 'edits': d}, open(f'dec_{tag}.json', 'w')); print(tag, put, 'edits', len(d), 'bytes', sum(len(x[1]) // 2 for x in d), sha(bytes(b))); return {**s, **t}
for how, tag in enumerate(('wait', 'ring', 'ask')): S = make(how, tag)
json.dump(S, open('at.json', 'w'))
