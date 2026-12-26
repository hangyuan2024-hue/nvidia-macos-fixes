#!/bin/bash
# Makes every changed driver file again from the author's package and compares it with what nvidia-all.command installs.
#   DRIVER=/path/to/pkgroot bash src/build.sh      pkgroot: the extracted package of GeekAudio 3.4.1 revision 13
# Needs Python with keystone-engine and capstone, and clang, lld and llvm 18 (Linux, or a Mac with the same names).
set -e
: "${DRIVER:?set DRIVER to the extracted pkgroot of GeekAudio 3.4.1 revision 13}"; export DRIVER
HERE=$(cd "$(dirname "$0")" && pwd); W=$(mktemp -d "${TMPDIR:-/tmp}/fixes.XXXXXX"); cp -R "$HERE"/. "$W"/; echo "working in $W"
M="$DRIVER/Library/GPUBundles/NVMTLDriver.bundle/Contents/MacOS"
sum() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
same() {   # key in deltas.txt, file
  if grep -q "^V $1 $(sum "$2") final$" "$W/package/deltas.txt"; then echo "same as in the package: $1 $(basename "$2")"; else echo "DIFFERENT: $1 $2"; BAD=1; fi
}
BAD=0
cd "$W/display";  python3 mkpatch.py "$DRIVER/Library/Extensions/NVRMFB.kext/Contents/MacOS/NVRMFB" NVRMFB.new fb.json > log.txt; same fb NVRMFB.new
cd "$W/graphics"; cp "$M/NVMTLDriver" NVMTL.orig; python3 1-video-frames.py > log.txt
cp NVMTL.new base.bin; python3 2-native-games.py >> log.txt; mv new.bin p2.bin
cp p2.bin base.bin; python3 3-dynamic-libraries.py >> log.txt; mv new.bin p3.bin
python3 4-compositor.py >> log.txt; same pl new.bin
cp "$DRIVER/Library/GPUBundles/nvmtl/libvulkan_nouveau.dylib" base.dylib; python3 5-vulkan-read-only-import.py >> log.txt; same vk new.dylib
cd "$W/decoders"; cp "$M/libnvencvt.dylib" enc.orig; python3 1-nvencvt-retry.py > log.txt; python3 2-nvencvt-wait.py >> log.txt; same cv dec_ring.bin
python3 3-own-decoders.py >> log.txt; same d5 libnvdec_hevc.dylib; same d4 libnvdec_h264_t2d.dylib; same d6 libnvdec_h264.dylib
cd "$W/encoders"; python3 mkrate.py > log.txt 2>&1 || { cat log.txt; exit 1; }; for g in "e _ga10x" "t _tu10x" "b "; do same "${g%% *}4" "libnvenc_h264${g#* }.dylib"; same "${g%% *}5" "libnvenc_hevc${g#* }.dylib"; done
[ "$BAD" = 0 ] && echo "ALL THE SAME"
exit "$BAD"
