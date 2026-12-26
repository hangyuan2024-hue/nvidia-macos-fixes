# nvidia-macos-fixes

N 卡黑苹果显卡驱动的修复包。一行命令装好：自己认显卡，装一样测一样，不合适的自动换回。

[English](#english)

> **测试版。** 这些改动大多已经在一台电脑上用着：联想拯救者 Y9000P 2022（i9-12900H，RTX 3060 Laptop 6 GB，macOS 15.8.1）。把它们合在一起的这个安装脚本，目前只在模拟环境里跑过，还没有在真机上整个跑过一遍。别的显卡和 macOS 26 也只在模拟环境里检查过。这不是驱动作者发布的官方版本，重要资料先备份再试。

## 修了什么

数字都是在上面那台电脑上量的。

| 现象 | 原因 | 修之前 → 修之后 |
| --- | --- | --- |
| 桌面卡，出现两个鼠标 | macOS 15 上，HiDPI 大桌面交给显示接口去缩小，上屏以后一直等不到回应，后面每一帧都被拒绝 | 15 秒里 344 帧全被拒绝 → 一次开机 13514 帧直接上屏，没有一帧迟到 |
| 剪映等软件导出的视频糊 | 驱动自带的编码器不管软件要多少码率，永远用固定的一档画质 | 软件要 60 Mbps 的 4K：H.264 给 1.6 → 10.9 Mbps，HEVC 给 13.7 → 75.2 Mbps；速度慢 4% 和 9% |
| 剪映自带的着色器大多用不了 | 驱动找不到它的动态库 | 201 个里能用 37 个 → 201 个 |
| 系统界面费时 | 系统画面程序每次刷新都把只读的大图重新复制一遍 | 3.6 → 1.1 毫秒 |
| 放 8 位视频费时 | 每一帧都停下来等上传 | 每帧 4.0 → 3.1 毫秒 |
| 显卡忙的时候，视频画面可能花 | 解码限时太短，解坏了也照样显示 | 给足时间，解坏的那一张重解 |
| 苹果原生游戏进新场景顿一下 | 编译着色器时画面停住等 | 停 475 → 0 毫秒 |
| 放视频这类轻活越来越慢 | macOS 按老 MacBook 的单位给 12 代以后的英特尔处理器定速度 | 1.5 → 4.1 GHz |
| 每隔一会儿卡一下，最久一秒 | 有的固态硬盘读完了不再通知系统（这台是三星 PM9A1） | 874 次读取有 84 次要多等 → 1380 次一次都没有 |

## 能不能用

- **显卡**：GTX 16、RTX 20 / 30 / 40 / 50。GTX 10 和更老的不行，驱动本身不支持。
- **系统**：macOS 15.5 以上，或者 macOS 26。
- **驱动**：[GeekAudio 3.4.1 第 13 版](https://github.com/GeekAudio/nvidia-macos-driver/releases/tag/v3.4.1-geekaudio.13-stable)可以全部用上。别的版本（包括 [HighDelay 3.4.2](https://github.com/HighDelay/nvidia-macos-driver-nvk/releases)）只做视频编解码、处理器、硬盘这几样。
- 还没装驱动的，它会先下载 GeekAudio 的安装包装好。OpenCore 要先按[驱动作者的说明](https://github.com/HighDelay/nvidia-macos-driver-nvk/blob/main/docs/OPENCORE-SETUP.md)配好。

## 怎么用

下载[压缩包](https://github.com/hangyuan2024-hue/nvidia-macos-fixes/archive/refs/heads/main.zip)到“下载”，双击解开，在终端运行：

```sh
bash ~/Downloads/nvidia-macos-fixes-main/nvidia-all.command
```

中间会要开机密码，最多重启一次（没装驱动的多一次），登录以后自己接着验证。

命令最后可以加一个词：

- `undo`：全部拿掉，驱动回到原版
- `game`：装 Windows 游戏环境，下载约 435 MB
- `ai`：装本地大模型，下载约 2.5 GB

## 它会动什么

- 显示驱动 `NVRMFB.kext`，图形驱动 `NVMTLDriver`、`libvulkan_nouveau`，视频编解码库 `libnvenc_*`、`libnvdec_*`、`libnvencvt`
- 新加三样：游戏加速 `libnvgame.dylib`，处理器的小驱动 `CoreSpeed.kext`，硬盘的小驱动 `DiskWake.kext`
- 重做一次系统的驱动集合（`AuxiliaryKernelExtensions.kc`）

不动 EFI，也不动 OpenCore 的配置。缺启动参数时，它只在屏幕上告诉你。

改之前都有备份。重启后要是进不了桌面，等两分钟，还不行就长按电源键关机再开，它会全部换回原来的。

## 出了问题

在 [Issues](../../issues) 里说一下现象，附上桌面上的 `nvidia-all.zip`。里面是驱动日志、测试数字和崩溃报告，账户名和序列号已经去掉。它不会自己上传任何东西。

## 交给驱动作者

这些改动最好进到驱动里，大家更新驱动就能用上，不用再装这个包。显示的两处和图形的一处已经写成源码补丁，放在 [upstream](upstream)。自带编码器、解码器的源码作者没有公开，那几处只能先用这个包。

## 源码和许可

每一处改动的源码都在 [src](src)。那里的 `build.sh` 能从原版驱动把改过的文件重新做一遍，和这个包里的逐个核对。

驱动来自 [NullMoth](https://github.com/nullmoth/nvidia-macos-driver)、[HighDelay](https://github.com/HighDelay/nvidia-macos-driver-nvk) 和 [GeekAudio](https://github.com/GeekAudio/nvidia-macos-driver)。这个包用和驱动一样的许可证 [PolyForm Noncommercial 1.0.0](LICENSE)：免费使用和修改，不能商用。别人的成果列在 [NOTICE](NOTICE)。

---

## English

Fixes for the NVIDIA Hackintosh driver by NullMoth, HighDelay and GeekAudio, in one command. The script recognises the card, tests every part after installing it, and puts back what does not fit. Its messages are in Chinese.

> **Test version.** Most of the changes are in use on one machine: Lenovo Legion Y9000P 2022, i9-12900H, RTX 3060 Laptop 6 GB, macOS 15.8.1. The script that installs all of them together has only run in a simulated environment so far, not yet from start to end on a real Mac. Other cards and macOS 26 have only been checked in that environment, too. This is not an official release of the driver. Back up what matters before you try it.

What it fixes, measured on that machine:

| Problem | Cause | Before → after |
| --- | --- | --- |
| Laggy desktop, two pointers | On macOS 15 a HiDPI desktop is left to the head's scaler; its first flip never completes and every later one is refused | 344 of 344 flips refused in 15 s → 13,514 flips in one boot, none late |
| Exported video looks soft | The carried encoders accept a bit rate but always use constant QP 23 | 4K at 60 Mbit/s asked: H.264 1.6 → 10.9, HEVC 13.7 → 75.2 Mbit/s; 4% and 9% slower |
| Most CapCut shaders refused | The driver does not resolve `@executable_path` in metallib imports | 37 → 201 of 201 |
| Compositor copies large read-only images at every refresh | They are not imported | 3.6 → 1.1 ms |
| 8-bit video uploads wait for the card | They are not queued | 4.0 → 3.1 ms a frame |
| Broken video pictures while the card is busy | Decoder time limit too short, failed pictures shown anyway | More time, failed pictures decoded again |
| Native games stop while shaders compile | Compilation runs on the thread that asked | 475 → 0 ms |
| Light work gets slower and slower | macOS asks 12th gen and later Intel cores for speeds in the wrong unit | 1.5 → 4.1 GHz |
| A hiccup now and then, up to a second | Some NVMe disks stop signalling finished reads (here a Samsung PM9A1) | 84 of 874 reads waited → 0 of 1,380 |

It works with GTX 16 and RTX 20 to 50 cards on macOS 15.5 or later and macOS 26. Everything applies to [GeekAudio 3.4.1 revision 13](https://github.com/GeekAudio/nvidia-macos-driver/releases/tag/v3.4.1-geekaudio.13-stable). On other versions, including HighDelay 3.4.2, it changes only the video codecs, the CPU and the disk part.

Download the [archive](https://github.com/hangyuan2024-hue/nvidia-macos-fixes/archive/refs/heads/main.zip) to Downloads, unpack it and run:

```sh
bash ~/Downloads/nvidia-macos-fixes-main/nvidia-all.command
```

Add `undo` to remove everything, `game` for a Windows game environment (435 MB), or `ai` for a local language model (2.5 GB).

It does not touch the EFI or the OpenCore configuration, and it uploads nothing. If the Mac does not reach the desktop after the restart, wait two minutes, then hold the power button and start again: everything is put back. For a problem, open an [issue](../../issues) and attach `nvidia-all.zip` from the Desktop.

Two display fixes and one graphics fix are ready as source patches in [upstream](upstream). The sources of every change are in [src](src); `src/build.sh` makes the changed files again from the original driver and compares them with this package. The licence is that of the driver, [PolyForm Noncommercial 1.0.0](LICENSE).
