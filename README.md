# AutolivePhoto

macOS 环境下用于将图片 / 视频转换为 **Apple Live Photo（iPhone 实况照片）** 的工具集成项目。

## 目录结构

```text
.
├── live-photo-maker/   # macOS 原生 Swift 桌面应用（视频转 Live Photo，内置小红书预设）
├── make-live-photo/    # Python + AVFoundation 实况图转换工具 / Skill（图集或视频转 Live Photo）
├── input/              # 本地输入素材目录（已加入 .gitignore）
└── output/             # 本地导出实况图目录（已加入 .gitignore）
```

## 上游项目与致谢

本项目整合了以下两个 MIT 开源项目：

1. **[ylongw/live-photo-maker](https://github.com/ylongw/live-photo-maker)**（位于 [`live-photo-maker/`](live-photo-maker/)）
   - 原生 Swift macOS 应用，无需 Xcode，通过 `live-photo-maker/build.sh` 即可使用 Command Line Tools 编译打包。
   - 支持时间轴裁剪、封面帧选择、自动色彩增强、HDR 导出，并内置「小红书 XHS」导出预设。
2. **[nicing/make-live-photo](https://github.com/nicing/make-live-photo)**（位于 [`make-live-photo/`](make-live-photo/)）
   - 基于 Python 与 Swift（AVFoundation）的命令行工具，可将有序图片序列或视频封装为符合 Apple Photos 规范的 Live Photo 配对资源。

## 本地快速使用

### 1. 编译运行 `LivePhotoMaker.app`

```bash
cd live-photo-maker
./build.sh
open LivePhotoMaker.app
```

> 如本机存在多版本 macOS SDK 导致 `xcrun --show-sdk-path` 与 `swiftc` 版本不一致，可在 `build.sh` 中显式指定匹配的 SDK（例如 `MacOSX26.5.sdk`）。

### 2. 使用 `make-live-photo` 命令行转换

```bash
python3 make-live-photo/scripts/make_live_photo.py \
  input/your_photo.jpg \
  --output-dir output \
  --name demo-live
```

详细参数说明请参考 [`make-live-photo/README.zh-CN.md`](make-live-photo/README.zh-CN.md) 与 [`live-photo-maker/README.md`](live-photo-maker/README.md)。
