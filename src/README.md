# Sources

这里是每一处改动的源码。`build.sh` 从 GeekAudio 3.4.1 第 13 版的原版安装包出发，把 13 个改过的驱动文件重新做一遍，再和 `nvidia-all.command` 里的逐个核对，应该一个字节都不差。

`build.sh` makes the 13 changed driver files again from the original package of GeekAudio 3.4.1 revision 13 and compares each with what `nvidia-all.command` installs. They should be the same to the byte.

```sh
pip install keystone-engine capstone      # also clang, lld and llvm 18
DRIVER=/path/to/pkgroot bash src/build.sh
```

| Folder | What it does |
| --- | --- |
| `display` | `NVRMFB`: HiDPI desktops on macOS 15 are composed into the raster; a lost flip completion no longer blocks the head; the pointer keeps moving |
| `graphics` | `NVMTLDriver`, in the order it is applied: 10-bit video frames take the queued upload in more cases (1); settings for native games, more background shader compilation (2); dynamic Metal libraries are found (3); WindowServer imports read-only memory and queues 8-bit video (4). `libvulkan_nouveau`: read-only host memory can be imported (5) |
| `decoders` | `libnvencvt` (1 and 2) and the driver's own decoders (3): more time for a picture, a failed picture is decoded again, no system timers while waiting |
| `encoders` | `libnvenc_h264*`, `libnvenc_hevc*`: rate control (`rate.c`), put in the place of an unused test routine (`mkrate.py`) |
| `games` | `libnvgame.dylib`: recognises a native game and gives the driver its settings; shaders compile in the background |
| `corespeed` | A small kernel extension for 12th gen and later Intel processors with two kinds of cores |
| `diskwake` | A small kernel extension for NVMe disks that stop signalling finished reads |
| `tests` | The programs that check every part on the Mac |
| `package` | `nvidia-all.command` itself: four parts, the start-up helper `guard.sh`, and `deltas.txt` with every changed byte |

The two kernel extensions, `libnvgame.dylib` and the test programs are not part of `build.sh`; their build scripts need Apple's linker and kernel headers.

The changes to `NVRMFB` and the dynamic library part of `NVMTLDriver` also exist as patches of the driver's own source, in [`../upstream`](../upstream).
