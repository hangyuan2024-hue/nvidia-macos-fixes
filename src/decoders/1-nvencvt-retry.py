#!/usr/bin/env python3
"""Patch the shipped libnvencvt.dylib (NVDEC decoders for VideoToolbox). In __TEXT file offset == vmaddr."""
import hashlib, json, struct, subprocess
H = bytes.fromhex
orig = open('enc.orig', 'rb').read(); b = bytearray(orig)
assert hashlib.sha256(orig).hexdigest() == '6f10df6c35cf4a04649baf62dc41e710bfe9355a0d40a3cbbda8fc0f99e606c6'
CAVE, END = 0x7cc30, 0x7d000
FLAG = 0x8cd58
syms = dict(bzero=0x69f4a, chan_submit=0x2bb60, chan_error=0x2bc70, now_ms=0x40600, wait_ampere=0x424f0, resume=0x4205e,
            no_completion=0x42218, gDLog=0x7f210, gDLogF=0x7f218, fprintf=0x69ff2, fflush=0x69fe0, getenv=0x6a010, s_local=0x7b3d7, in_use=FLAG)
subprocess.run(['clang-18', '-target', 'x86_64-elf', '-c', '1-nvencvt-retry.s', '-o', 'cave.o'], check=True)
subprocess.run(['ld.lld-18', f'-Ttext={CAVE:#x}', '-e', 'hevc_check', *[f'--defsym={k}={v:#x}' for k, v in syms.items()], 'cave.o', '-o', 'cave.elf'], check=True)
subprocess.run(['llvm-objcopy-18', '-O', 'binary', '-j', '.text', 'cave.elf', 'cave.bin'], check=True)
at = {l.split()[2]: int(l.split()[0], 16) for l in subprocess.run(['llvm-nm-18', 'cave.elf'], check=True, capture_output=True, text=True).stdout.splitlines()}
code = open('cave.bin', 'rb').read()
assert CAVE + len(code) <= END and set(orig[0x7cc24:END]) == {0}
assert orig[0x7b3d7:0x7b3d7+19] == b'NVDEC_MAIN10_LOCAL\0'
def nops(n):
    out = b''
    while n: k = min(n, 9); out += {1:H('90'),2:H('6690'),3:H('0f1f00'),4:H('0f1f4000'),5:H('0f1f440000'),6:H('660f1f440000'),7:H('0f1f8000000000'),8:H('0f1f840000000000'),9:H('660f1f840000000000')}[k]; n -= k
    return out
rel = lambda op, src, dst: H(op) + struct.pack('<i', dst - (src + 5))
def put(a, new, old, name):
    old = H(old) if isinstance(old, str) else bytes(old)
    assert len(new) == len(old), (name, len(new), len(old)); assert orig[a:a+len(old)] == old, (name, orig[a:a+len(old)].hex())
    b[a:a+len(new)] = new; print(f'{name:62s} {a:#x} +{len(new)}')
put(CAVE, code, bytes(len(code)), 'added code')
put(0x41010, rel('e8', 0x41010, at['hevc_setup']), rel('e8', 0x41010, syms['bzero']), 'HEVC: time limit in the picture setup')
put(0x2cc64, rel('e8', 0x2cc64, at['h264_setup']), rel('e8', 0x2cc64, syms['bzero']), 'H.264: time limit in the picture setup')
put(0x4204a, rel('e9', 0x4204a, at['hevc_check']) + nops(15), '418b4500' + '4439f0' + '0f85c1010000' + '488b8368040000', 'HEVC: look at the answer, decode again if it is bad')
put(0x3f527, rel('e8', 0x3f527, at['local_ok']) + nops(3), '6641817c243e0622', 'references in video memory: which cards and programs')
put(0x3f5b1, rel('e8', 0x3f5b1, at['local_take']) + nops(10), 'b901000000' + '31c0' + 'f00fb10d98d70400', 'references in video memory: two decoders')
for a, old in ((0x3f658, 'c705f6d6040000000000'), (0x3fec0, 'c7058ece040000000000')):
    put(a, H('f0ff0d') + struct.pack('<i', FLAG - (a + 7)) + nops(3), old, 'references in video memory: give one back')
# LC_UUID
ncmds = struct.unpack_from('<I', orig, 16)[0]; o = 32; cs = None
for _ in range(ncmds):
    c, sz = struct.unpack_from('<II', orig, o)
    if c == 0x1b: uo = o + 8
    if c == 0x1d: cs = struct.unpack_from('<II', orig, o + 8)
    o += sz
put(uo, orig[uo:uo+12] + H('0fa50003'), orig[uo:uo+16], 'LC_UUID')
print('uuid', orig[uo:uo+16].hex(), '->', bytes(b[uo:uo+16]).hex())
# ad-hoc signature: page hashes
CS, CSN = cs
magic, length, count = struct.unpack('>III', orig[CS:CS+12]); assert magic == 0xfade0cc0
for k in range(count):
    t, o = struct.unpack('>II', orig[CS+12+8*k:CS+20+8*k]); m = struct.unpack('>I', orig[CS+o:CS+o+4])[0]
    print(f'blob {t:#x} at {o:#x} magic {m:#x}')
    if m == 0xfade0c02:
        cdlen, ver, flags, hashoff, ident, nspec, ncode, limit = struct.unpack('>8I', orig[CS+o+4:CS+o+36]); hsz, htype, plat, pg = orig[CS+o+36:CS+o+40]
        assert (hsz, htype, pg) == (32, 2, 12) and limit == CS, (hsz, htype, pg, limit, CS); CD = CS + o
print('identifier', orig[CD+ident:orig.index(0, CD+ident)].decode(), 'flags', hex(flags), 'ncode', ncode)
pages = sorted({i >> 12 for i in range(limit) if b[i] != orig[i]})
page = lambda buf, p: hashlib.sha256(bytes(buf[p << 12:min((p+1) << 12, limit)])).digest()
assert all(page(orig, p) == orig[CD+hashoff+32*p:CD+hashoff+32*p+32] for p in range(ncode)), 'the original does not verify'
for p in pages: b[CD+hashoff+32*p:CD+hashoff+32*p+32] = page(b, p)
bad = sum(page(b, p) != bytes(b[CD+hashoff+32*p:CD+hashoff+32*p+32]) for p in range(ncode))
print('pages', [hex(p << 12) for p in pages], 'bad page hashes', bad)
open('enc.new', 'wb').write(b)
d, i = [], 0
while i < len(b):
    if b[i] != orig[i]:
        j = i
        while j < len(b) and (b[j] != orig[j] or bytes(b[j:j+8]) != orig[j:j+8]): j += 1
        d.append((i, orig[i:j].hex(), bytes(b[i:j]).hex())); i = j
    else: i += 1
json.dump({'src': hashlib.sha256(orig).hexdigest(), 'dst': hashlib.sha256(b).hexdigest(), 'uuid': bytes(b[uo:uo+16]).hex(), 'edits': d, 'at': at}, open('dec.json', 'w'))
print('cave', hex(CAVE), 'to', hex(CAVE+len(code)), 'of', hex(END), 'edits', len(d), 'bytes', sum(len(x[1])//2 for x in d), 'dst', hashlib.sha256(b).hexdigest())
