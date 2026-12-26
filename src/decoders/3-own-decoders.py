#!/usr/bin/env python3
"""The driver's own decoder libraries (RTX 20, GTX 1660, RTX 50, and what macOS' decoder service uses on RTX 30): the card gets more time for a picture, and a picture that came back with an error is decoded again. In __TEXT file offset == vmaddr."""
import hashlib, json, struct, subprocess
import os; DRIVER = os.environ['DRIVER']   # the folder pkgroot of GeekAudio 3.4.1 revision 13
H = bytes.fromhex; sha = lambda x: hashlib.sha256(x).hexdigest(); D = DRIVER + '/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/'
LIMIT = 0x40000000
P = {'libnvdec_h264': dict(hevc=0, sha='6068bacc', cave=(0xa5a0, 0xb000), hook=0x78b4, old='418b06' '4439f8' '488b9530fdffff' '0f88c9000000', late=0x7990, go=0x78c7, wait=0x7759, ANS=0x1400, TRY=0x1ff8, limit=(0x6e58, '41c7475440f6d304', '41c74754' + struct.pack('<I', LIMIT).hex())),
     'libnvdec_hevc': dict(hevc=1, sha='64b2353a', cave=(0xed20, 0xf000), hook=0x9e2a, old='418b4500' '4439f8' '0f88b0000000', late=0x9ee7, go=0x9e37, wait=0x9c00, ANS=0x800, TRY=0x3ff8, limit=(0x873b, '69c010270000', 'b8' + struct.pack('<I', LIMIT).hex() + '90'))}
P['libnvdec_h264_t2d'] = dict(P['libnvdec_h264'], sha='fdfd6e9c')
def nops(n):
    out = b''
    while n: k = min(n, 9); out += {1:H('90'),2:H('6690'),3:H('0f1f00'),4:H('0f1f4000'),5:H('0f1f440000'),6:H('660f1f440000'),7:H('0f1f8000000000'),8:H('0f1f840000000000'),9:H('660f1f840000000000')}[k]; n -= k
    return out
def build(name):
    p = P[name]; orig = open(D + name + '.dylib', 'rb').read(); assert sha(orig).startswith(p['sha']); b = bytearray(orig); lo, hi = p['cave']; assert set(orig[lo:hi]) == {0}
    s = open('3-own-decoders.s').read().replace('DEC', 'rbx' if p['hevc'] else 'rdx').replace('CELL', 'r13' if p['hevc'] else 'r14')
    open('t.s', 'w').write(s); subprocess.run(['clang-18', '-target', 'x86_64-elf', *[f'-Wa,-defsym,{k}={v}' for k, v in dict(HEVC=p['hevc'], ANS=p['ANS'], TRY=p['TRY'], TRIES=3, GIVEUP=8).items()], '-c', 't.s', '-o', 't.o'], check=True)
    subprocess.run(['ld.lld-18', f'--section-start=.code={lo:#x}', '-e', '0', *[f'--defsym={k}={p[k]:#x}' for k in ('late', 'go', 'wait')], 't.o', '-o', 't.elf'], check=True); subprocess.run(['llvm-objcopy-18', '-O', 'binary', '-j', '.code', 't.elf', 't.bin'], check=True); code = open('t.bin', 'rb').read(); assert lo + len(code) <= hi
    def put(a, new, old, what): new, old = bytes(new), H(old); assert len(new) == len(old) and orig[a:a+len(old)] == old, (name, what, orig[a:a+len(old)].hex()); b[a:a+len(new)] = new
    b[lo:lo+len(code)] = code; put(p['hook'], b'\xe9' + struct.pack('<i', lo - p['hook'] - 5) + nops(len(H(p['old'])) - 5), p['old'], 'after the wait'); a, x, y = p['limit']; put(a, H(y), x, 'time limit')
    o = 32
    for _ in range(struct.unpack_from('<I', orig, 16)[0]):
        c, z = struct.unpack_from('<II', orig, o)
        if c == 0x1b: b[o + 8 + 15] ^= 0x5a
        if c == 0x1d: CS = struct.unpack_from('<I', orig, o + 8)[0]
        o += z
    magic, length, count = struct.unpack('>III', orig[CS:CS+12]); assert magic == 0xfade0cc0; done = 0
    for k in range(count):
        ty, q = struct.unpack('>II', orig[CS+12+8*k:CS+20+8*k])
        if struct.unpack('>I', orig[CS+q:CS+q+4])[0] != 0xfade0c02: continue
        hashoff, ident, nspec, ncode, limit = struct.unpack_from('>5I', orig, CS + q + 16); hs, ht, _, ps = struct.unpack_from('>4B', orig, CS + q + 36); assert (hs, ht, ps, limit) == (32, 2, 12, CS), (hs, ht, ps); CD = CS + q; done += 1
        page = lambda buf, i: hashlib.sha256(bytes(buf[i << 12:min((i + 1) << 12, limit)])).digest(); assert all(page(orig, i) == orig[CD+hashoff+32*i:CD+hashoff+32*i+32] for i in range(ncode)), 'the original does not verify'
        for i in range(ncode): b[CD+hashoff+32*i:CD+hashoff+32*i+32] = page(b, i)
    assert done == 1; d, i = [], 0
    while i < len(b):
        if b[i] != orig[i]:
            j = i
            while j < len(b) and bytes(b[j:j+8]) != orig[j:j+8]: j += 1
            d.append((i, orig[i:j].hex(), bytes(b[i:j]).hex())); i = j
        else: i += 1
    open(name + '.dylib', 'wb').write(b); print(name, 'code', len(code), 'of', hi - lo, 'edits', len(d), 'bytes', sum(len(x[1]) // 2 for x in d), sha(bytes(b))); return dict(src=sha(orig), dst=sha(bytes(b)), edits=d)
json.dump({n: build(n) for n in P}, open('own.json', 'w'))
