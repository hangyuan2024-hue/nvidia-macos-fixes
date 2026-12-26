import subprocess, os
F = '-target x86_64-apple-macos15.0 -O2 -Wall -Wextra -Wno-incompatible-library-redeclaration -Wno-unused-const-variable -fno-stack-protector -ffreestanding -fvisibility=hidden'.split()
subprocess.run(['clang-18', *F, '-c', 'nvgame.c', '-o', 'nvgame.o'], check=True)
u = [l.split()[-1] for l in subprocess.run(['llvm-nm-18', '-u', 'nvgame.o'], capture_output=True, text=True, check=True).stdout.splitlines()]
os.makedirs('stubs/CoreFoundation.framework', exist_ok=True); left = set(u)
def tbd(path, inst, sy): open(path, 'w').write("--- !tapi-tbd\ntbd-version:     4\ntargets:         [ x86_64-macos ]\ninstall-name:    '%s'\ncurrent-version: 1\nexports:\n  - targets:         [ x86_64-macos ]\n    symbols:         [ %s ]\n...\n" % (inst, ', '.join(sy)))
cf = sorted(x for x in left if x.startswith('_CF')); left -= set(cf); ob = sorted(x for x in left if x.startswith(('_objc_', '_sel_', '_class_', '_method_'))); left -= set(ob)
tbd('stubs/CoreFoundation.framework/CoreFoundation.tbd', '/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation', cf); tbd('stubs/libobjc.tbd', '/usr/lib/libobjc.A.dylib', ob); tbd('stubs/libSystem.tbd', '/usr/lib/libSystem.B.dylib', sorted(left) + ['dyld_stub_binder'])
print('libSystem:', ' '.join(sorted(left)))
ln = 'ld64.lld-18 -arch x86_64 -platform_version macos 15.0 15.0 -dylib -install_name /Library/GPUBundles/nvmtl/libnvgame.dylib -Lstubs -Fstubs -lSystem -lobjc -framework CoreFoundation -adhoc_codesign -dead_strip nvgame.o'.split()
subprocess.run([*ln, '-x', '-o', 'libnvgame.dylib'], check=True); subprocess.run([*ln, '-o', 'nvgame.sym'], check=True); print('size', os.path.getsize('libnvgame.dylib'))

