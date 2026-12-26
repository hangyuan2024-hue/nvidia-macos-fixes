#!/usr/bin/env python3
"""Puts nvidia-all.command together: part1..4.sh, the programs, the small drivers, the differences and the two extras."""
import base64, gzip, hashlib, re, sys
C = '../../'; Q = C + 'u/pkg/'; h = lambda b: hashlib.sha256(b).hexdigest(); rd = lambda p: open(p, 'rb').read()
def z(b): e = base64.b64encode(gzip.compress(b, 9, mtime=0)).decode(); return '\n'.join(e[i:i+160] for i in range(0, len(e), 160))
FILES = [('delta.pl', Q + 'delta.pl', 755), ('deltas', Q + 'deltas.txt', 644), ('guard.sh', Q + 'guard.sh', 755), ('speed.sh', Q + 'speed.sh', 755), ('wake.sh', Q + 'wake.sh', 755), ('net.sh', Q + 'net.sh', 755),
         ('mactest6', C + 'p6/test/mactest6-mac', 755), ('gametest', C + 'native3/test/gametest-mac', 755), ('vidtest', C + 'u/test/vidtest-mac', 755), ('disktest', C + 'p9/test/disktest-mac', 755), ('filmtest', C + 'p7/test/filmtest-mac', 755),
         ('libnvgame.dylib', C + 'native/helper/libnvgame.dylib', 644), ('CoreSpeed.kext/Contents/MacOS/CoreSpeed', C + 'p6/kext/CoreSpeed', 755), ('CoreSpeed.kext/Contents/Info.plist', Q + 'CoreSpeed.plist', 644),
         ('DiskWake.kext/Contents/MacOS/DiskWake', C + 'p9/kext/DiskWake', 755), ('DiskWake.kext/Contents/Info.plist', Q + 'DiskWake.plist', 644)]
KITS = {'mem': [('cardmem', C + 'mem/cardmem-mac', 755)], 'game': [('game.sh', Q + 'game.sh', 755), ('gtest.exe', C + 'game/t/gtest.exe', 644)], 'ai': [('ai.sh', Q + 'ai.sh', 755), ('chat.sh', Q + 'chat.sh', 755), ('nvchat', C + 'chat/nvchat-mac', 755), ('overlay.tgz', C + 'ai/mac15/overlay.tgz', 644)]}
def block(n, name, data, mode): return f'unpack "$W/{name}" {h(data)} {mode} <<\'F{n}\'\n{z(data)}\nF{n}\n'
def build(out, swap={}, kits=True, body=lambda s: s):   # swap: other contents for some files (the stand-in Mac has programs of its own)
    get = lambda name, path: swap[name] if name in swap else rd(path); n = 0; blocks = 'mkdir -p "$W/CoreSpeed.kext/Contents/MacOS" "$W/DiskWake.kext/Contents/MacOS" || exit 1\n'; sizes = {}
    for name, path, mode in FILES: b = block(n, name, get(name, path), mode); sizes[name] = len(b); blocks += b; n += 1
    more = ''
    for k, fs in KITS.items():
        more += f'kit_{k}() {{\n'
        for name, path, mode in fs if kits else []: b = block(n, name, get(name, path), mode); sizes[name] = len(b); more += b; n += 1
        more += ':\n}\n'
    s = body(''.join(open(Q + f'part{i}.sh').read() for i in (1, 2, 3, 4)))
    for a, b in {'@LS@': h(get('libnvgame.dylib', C + 'native/helper/libnvgame.dylib')), '@FILES@': (blocks + more).rstrip('\n')}.items(): assert s.count(a) == 1, (a, s.count(a)); s = s.replace(a, b)
    assert not re.search(r'@[A-Z0-9]+@', re.sub(r"<<'F[0-9]+'\n.*?\nF[0-9]+\n", '', s, flags=re.S)), 'left over'; open(out, 'w').write(s); return len(s.encode()), h(s.encode()), sizes
if __name__ == '__main__':
    n, x, sizes = build(Q + 'nvidia-all.command', kits='nokits' not in sys.argv); print(n, x); print(sorted(sizes.items(), key=lambda t: -t[1])[:12])
