# For the authors of the driver

给驱动作者的源码补丁，对着 [HighDelay/nvidia-macos-driver-nvk](https://github.com/HighDelay/nvidia-macos-driver-nvk) 的 `main`（1dbd9aab，2026-12-25）写的。每份只改一件事，正文在同名的 `.md` 里。

Patches against `main` of HighDelay/nvidia-macos-driver-nvk (1dbd9aab, 25 December 2026). One change each; the description is in the `.md` file of the same name.

1. [Compose HiDPI desktops into the raster on Sequoia](1-sequoia-hidpi.md) · [diff](1-sequoia-hidpi.diff)
2. [Present again after a lost flip completion](2-lost-flip.md) · [diff](2-lost-flip.diff)
3. [Resolve `@executable_path` and `@loader_path` metallib imports](3-metallib-imports.md) · [diff](3-metallib-imports.diff)
4. [The carried encoders should follow the bit rate an app asks for](4-encoder-bit-rate.md): their source is not public, so this one is a request with a working implementation in [`src/encoders`](../src/encoders)
