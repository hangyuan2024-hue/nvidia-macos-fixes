#!/usr/bin/env python3
"""All versions of every driver file that any of my packages ever put on a Mac, as differences from the author's original (GeekAudio 3.4.1 revision 13)."""
import hashlib, os
sha = lambda b: hashlib.sha256(b).hexdigest(); rd = lambda p: open(p, 'rb').read(); C = '../../'; S = C + 'geekpkg/x/pkgroot/Library/'; M = S + 'GPUBundles/NVMTLDriver.bundle/Contents/MacOS/'
FILES = [  # key, where it is on the Mac, the original, the version that is wanted, versions of earlier packages
 ('fb', '/Library/Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB', S + 'Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB', C + 'u/fb/NVRMFB.new', [('fifteen', C + 'patch/NVRMFB.new')]),
 ('pl', '/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver', M + 'NVMTLDriver', C + 'p5/plug/new.bin', [('ws', C + 'p5/plug/ws.bin'), ('ro', C + 'p5/plug/ro.bin'), ('old1', C + 'plug/NVMTL.new'), ('old2', C + 'native/plug/new.bin'), ('old3', C + 'native4/plug/new.bin'), ('old4', C + 'p7/plug/with.bin'), ('old5', C + 'p7/plug/without.bin')]),
 ('vk', '/Library/GPUBundles/nvmtl/libvulkan_nouveau.dylib', S + 'GPUBundles/nvmtl/libvulkan_nouveau.dylib', C + 'p5/vk/new.dylib', []),
 ('cv', '/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/libnvencvt.dylib', M + 'libnvencvt.dylib', C + 'p7/dec/dec_ring.bin', [('old1', C + 'vid/fix/enc.new'), ('old2', C + 'enc/fix/enc.vram'), ('old3', C + 'enc/fix/enc.big'), ('old4', C + 'p7/dec/dec_ask.bin'), ('old5', C + 'p7/dec/dec_wait.bin')])]
for k, n in (('d5', 'libnvdec_hevc'), ('d4', 'libnvdec_h264_t2d'), ('d6', 'libnvdec_h264')): FILES.append((k, '/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/' + n + '.dylib', M + n + '.dylib', C + f'u/dec/{n}.dylib', []))
for k, n in (('e4', 'libnvenc_h264_ga10x'), ('e5', 'libnvenc_hevc_ga10x'), ('t4', 'libnvenc_h264_tu10x'), ('t5', 'libnvenc_hevc_tu10x'), ('b4', 'libnvenc_h264'), ('b5', 'libnvenc_hevc')):
    FILES.append((k, '/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS/' + n + '.dylib', M + n + '.dylib', C + f'u/rate/{n}.dylib', [('old1', C + f'enc/fix/{n.split("_")[1]}.vram')] if k in ('e4', 'e5') else []))
def edits(x, y):
    assert len(x) == len(y); d, i, n = [], 0, len(x)
    while i < n:
        if x[i:i+4096] == y[i:i+4096]: i += 4096; continue
        if x[i] == y[i]: i += 1; continue
        j = i
        while j < n and x[j:j+10] != y[j:j+10]: j += 1
        d.append((i, x[i:j].hex(), y[i:j].hex())); i = j
    return d
def make():
    out, table = [], []
    for k, path, o, w, old in FILES:
        O = rd(o); out.append(f'F {k} {sha(O)} {path}'); seen = {sha(O)}
        for name, p in [('final', w)] + old:
            b = rd(p); h = sha(b)
            if h in seen: print('  twice', k, name); continue
            seen.add(h); e = edits(O, b); out.append(f'V {k} {h} {name}'); out += [f'{a:x} {x} {y}' for a, x, y in e]; print(k, name, h[:12], len(e), 'edits', sum(len(x) // 2 for _, x, _ in e), 'bytes')
        table.append((k, path, sha(O), sha(rd(w))))
    return '\n'.join(out) + '\n', table
if __name__ == '__main__':
    import gzip, base64
    t, T = make(); open('deltas.txt', 'w').write(t); print(len(t), len(gzip.compress(t.encode(), 9)), len(base64.b64encode(gzip.compress(t.encode(), 9)))); import lzma; print('xz', len(lzma.compress(t.encode(), preset=9 | lzma.PRESET_EXTREME)))
    for r in T: print(*[x[-60:] if i == 1 else x[:12] for i, x in enumerate(r)])
