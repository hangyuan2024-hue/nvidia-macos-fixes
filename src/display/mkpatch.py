#!/usr/bin/env python3
"""Build the patched NVRMFB from the shipped r13 binary. File offset == vmaddr inside __TEXT (fileoff 0, vmaddr 0)."""
import hashlib, struct, sys, json
from keystone import Ks, KS_ARCH_X86, KS_MODE_64
SRC, DST, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
b = bytearray(open(SRC, 'rb').read())
assert hashlib.sha256(b).hexdigest() == '0195859ddb85040345b7cd2f38df502c33169ce69ca88dc561f35fa67cd93941'
orig = bytes(b)
ks = Ks(KS_ARCH_X86, KS_MODE_64)
def asm(text, addr):
    code, _ = ks.asm(text, addr)
    return bytes(code)
relocs = []
for l in open('relocs.txt'):
    p = l.split()
    if len(p) >= 7 and len(p[0]) == 8 and p[1] in ('True', 'False'):
        relocs.append((int(p[0], 16), {'long': 4, 'quad': 8}[p[2]]))
def put(addr, new, old=None, name=''):
    new = bytes(new)
    if old is not None:
        old = bytes(old); assert len(old) == len(new), (name, len(old), len(new))
        assert bytes(b[addr:addr+len(old)]) == old, (name, b[addr:addr+len(old)].hex())
    for r, n in relocs:
        assert not (r < addr + len(new) and addr < r + n), ('relocation inside patch', name, hex(r))
    b[addr:addr+len(new)] = new
    print(f'{name:34s} 0x{addr:05x} +{len(new)}')
H = bytes.fromhex
SEEN, FAULT, BUDGET_AT = 0x15a08, 0x15a09, 0x15a0a      # 0x15a0a..0x15a0f: alignment padding before fFlipSubmitAbs
BUDGET = 12
FAULTLOG = 0x17310

# ---- code cave: the body of trialScaledMode(). Only probeScalerLimit() calls it, and only with nvfbscalerprobe=1.
CAVE, CAVE_END = 0x2a610, 0x2a7fc
stub = asm('mov byte ptr [rdx], 0; xor eax, eax; ret', CAVE)       # "not conclusive, not supported"
heal_prior = (CAVE + len(stub) + 15) & ~15
c_prior = asm(f'''
    push rbp; mov rbp, rsp; push rbx; push rax
    mov rbx, rdi
    call {FAULTLOG:#x}
    movzx eax, byte ptr [rbx + {BUDGET_AT:#x}]
    cmp al, {BUDGET}
    jae fault
    inc byte ptr [rbx + {BUDGET_AT:#x}]
    mov byte ptr [rbx + {SEEN:#x}], 0
    mov eax, 1
    jmp out
fault:
    mov byte ptr [rbx + {FAULT:#x}], 1
    xor eax, eax
out:
    add rsp, 8; pop rbx; pop rbp; ret
''', heal_prior)
heal_late = (heal_prior + len(c_prior) + 15) & ~15
c_late = asm(f'''
    movzx eax, byte ptr [rbp + 0x28]
    or al, byte ptr [rbp - 0x130]
    push rbp; mov rbp, rsp; push r14; push rbx
    mov r14d, eax
    mov rbx, rdi
    call {FAULTLOG:#x}
    test r14b, 1
    jne fault
    movzx eax, byte ptr [rbx + {BUDGET_AT:#x}]
    cmp al, {BUDGET}
    jae fault
    inc byte ptr [rbx + {BUDGET_AT:#x}]
    mov eax, 1
    jmp out
fault:
    mov byte ptr [rbx + {FAULT:#x}], 1
    xor eax, eax
out:
    pop rbx; pop r14; pop rbp; ret
''', heal_late)
prior_ok = (heal_late + len(c_late) + 15) & ~15
c_ok = asm(f'mov byte ptr [rdi + {BUDGET_AT:#x}], 0; jmp 0x179df', prior_ok)
cave = bytearray(b'\xcc' * (prior_ok + len(c_ok) - CAVE))   # the rest of the dead function stays as it was
for at, code in ((CAVE, stub), (heal_prior, c_prior), (heal_late, c_late), (prior_ok, c_ok)):
    cave[at-CAVE:at-CAVE+len(code)] = code
assert prior_ok + len(c_ok) < CAVE_END
put(CAVE, cave, name='cave (dead trialScaledMode)')

# 1. root cause: macOS 15 (Darwin 24) uses the same system-scaled scanout as macOS 26 (Darwin 25)
put(0x20feb, H('8b00' 'd1e8' '2c0c' '8b4dec' 'ffc9' '09c1'), H('8b00' '83f019' '8b4dec' '83f101' '09c1'), 'system scaling on Darwin 24 and 25')
# 2. a cursor-only / gamma-only commit no longer depends on the presentation fault
put(0x17519, H('443a8f') + struct.pack('<I', FAULT) + H('7232'), H('f687095a0100017532'), 'cursor independent of the fault')
# 3a. prior flip reported stuck: forget the stale completion slot and present, bounded
put(0x179ce, (asm(f'call {heal_prior:#x}', 0x179ce) + asm('test al, al', 0) + asm('jne 0x179f5', 0x179d5)
              + H('e9') + struct.pack('<i', 0x17554 - 0x179dc) + H('0f1f00')),
    H('e83df9ffff' 'c683095a010001' 'e975fbffff'), 'stale prior flip recovers')
# 3b. a flip accepted but not seen within 100 ms is verified by the next submit, as at 143 Hz and above
put(0x18a23, H('488bbde8feffff') + asm(f'call {heal_late:#x}', 0x18a2a) + H('88c390'),
    H('488b9de8feffff' '4889df' 'e99cefffff'), 'late flip handed to next submit')
# 3c. the same recovery when a cached scanout surface is reused
put(0x3672b, asm(f'call {heal_prior:#x}', 0x3672b) + H('0f1f8000000000'),
    H('e8e00bfeff' 'c683095a010001'), 'surface reuse recovers')
# 3d. a completion that did arrive gives the recovery budget back
put(0x1792e, H('0f85') + struct.pack('<i', prior_ok - 0x17934), H('0f85ab000000'), 'budget restored on success')
# 4. own UUID, so the loaded kext can be told from the original
u = orig.find(H('42a08fed80b93ea8a3ef151b3ea90f80')); assert u > 0 and orig.find(H('42a08fed80b93ea8a3ef151b3ea90f80'), u+1) < 0
put(u, H('42a08fed80b93ea8a3ef151b0fa50002'), orig[u:u+16], 'LC_UUID')

# ---- ad-hoc signature: refresh the page hashes of the changed pages
CS, LIMIT = 547216, 547216
magic, length, count = struct.unpack('>III', b[CS:CS+12]); assert magic == 0xfade0cc0
t, o = struct.unpack('>II', b[CS+12:CS+20]); assert t == 0
hashoff, ident, nspec, ncode, limit = struct.unpack('>IIIII', b[CS+o+16:CS+o+36]); assert limit == LIMIT
pages = sorted({i >> 12 for i in range(LIMIT) if b[i] != orig[i]})
for p in pages:
    h = hashlib.sha256(b[p << 12:min((p+1) << 12, LIMIT)]).digest()
    b[CS+o+hashoff+32*p:CS+o+hashoff+32*p+32] = h
cdlen = struct.unpack('>I', b[CS+o+4:CS+o+8])[0]
print('pages rehashed', [hex(p << 12) for p in pages], 'cdhash', hashlib.sha256(b[CS+o:CS+o+cdlen]).hexdigest()[:40])
open(DST, 'wb').write(b)
# ---- diff list
d, i = [], 0
while i < len(b):
    if b[i] != orig[i]:
        j = i
        while j < len(b) and (b[j] != orig[j] or bytes(b[j:j+6]) != orig[j:j+6]): j += 1
        d.append((i, orig[i:j].hex(), bytes(b[i:j]).hex())); i = j
    else: i += 1
json.dump({'src': hashlib.sha256(orig).hexdigest(), 'dst': hashlib.sha256(b).hexdigest(), 'edits': d,
           'cdhash': hashlib.sha256(b[CS+o:CS+o+cdlen]).hexdigest()[:40]}, open(OUT, 'w'))
print('edits', len(d), 'bytes', sum(len(x[1])//2 for x in d), 'dst', hashlib.sha256(b).hexdigest())
print('labels', {k: hex(v) for k, v in dict(heal_prior=heal_prior, heal_late=heal_late, prior_ok=prior_ok).items()})
