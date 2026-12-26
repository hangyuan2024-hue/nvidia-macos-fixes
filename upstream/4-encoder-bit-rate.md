# [Feature] The carried encoders should follow the bit rate an app asks for

**What should it do, and why does it matter to you?**

`libnvenc_h264*` and `libnvenc_hevc*` accept `AverageBitRate` but always encode at constant QP 23 (`NVENC_VT_VERBOSE=1` prints it), and they ignore `DataRateLimits`. Every export gets the same quality whatever the app asks for, so CapCut exports looked soft at any setting.

RTX 3060 Laptop, macOS 15.8.1, VideoToolbox, a synthetic 3840x2160 clip, 60 Mbit/s asked:

| | Carried library | With rate control |
| --- | --- | --- |
| H.264 | 1.6 Mbit/s, 46.0 dB, 125 fps | 10.9 Mbit/s, 46.8 dB, 119 fps |
| HEVC | 13.7 Mbit/s, 44.0 dB, 95 fps | 75.2 Mbit/s, 46.6 dB, 86 fps |

dB is luma PSNR against the source. H.264 reaches its lowest QP before it reaches the rate on this clip. HEVC goes over because non-real-time sessions aim 1.3 times high; that is one constant.

I have a rate control in C that picks one QP per picture from the requested rate, the size of the last pictures and the key-frame interval. `DataRateLimits` is a cap, and a picture that does not fit the engine's output buffer is encoded once more, coarser. The source of these libraries is not in the repository, so I run it as a patch of the shipped files: `src/encoders/rate.c` and `src/encoders/mkrate.py` in the repository linked below. All six libraries are unchanged in 3.4.2, so it applies there too.

If the source can take it, the C file should fit nearly as it is. Only the GA10x pair has run on hardware; the TU10x and RTX 50 pairs were only checked in an emulator.
