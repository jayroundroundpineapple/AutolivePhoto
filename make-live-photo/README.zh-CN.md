# Make Live Photo

[English](README.md)

将有序静态图片或单个视频制作成可被 Apple Photos 识别的 Live Photo 配对资源。skill 会生成一张封面 JPG、一段配对 MOV，以及记录共享标识的 manifest。

## 功能

- 将 JPG、PNG、HEIC、WebP 等静态图片序列制作为 Live Photo。
- 将单个视频转为 3 秒 Live Photo。
- 短视频自动循环；长视频可截取开头、居中或结尾 3 秒，也可将整段压缩为延时 Live Photo。
- 按场景保留、静音、截取、循环或加速原视频音频。
- 写入 Apple Photos 识别配对所需的内容标识和 `still-image-time` 定时元数据轨。

## 运行环境

- macOS，安装 Xcode Command Line Tools（提供 `xcrun` 和 Swift）
- `ffmpeg`、`exiftool`
- Python 3 与 PyObjC Quartz

```bash
brew install ffmpeg exiftool
python3 -m pip install --user pyobjc-framework-Quartz
```

## 安装为 Codex Skill

```bash
git clone https://github.com/nicing/make-live-photo.git \
  ~/.codex/skills/make-live-photo
```

安装后重启 Codex。skill 入口为 [`SKILL.md`](SKILL.md)。

## 用法

### 静态图片序列

传入文件夹时，按自然文件名顺序播放：

```bash
python3 scripts/make_live_photo.py \
  /path/to/images \
  --output-dir /path/to/output \
  --name my-live-photo
```

需要指定播放顺序时，显式传入文件：

```bash
python3 scripts/make_live_photo.py \
  001-after.png 001-before.png 002-after.png 002-before.png \
  --output-dir /path/to/output \
  --name ordered-live-photo
```

常用图片选项：

```bash
--total-duration 4.5
--seconds-per-image 0.4
--cover middle
--size 1440x1920
--fit contain
```

### 视频

视频模式的成片固定为 3 秒：

```bash
python3 scripts/make_live_photo.py \
  /path/to/input.mp4 \
  --video-mode start \
  --audio keep \
  --output-dir /path/to/output \
  --name video-live-photo
```

`--video-mode` 可选：

- `auto`：短视频自动循环；长视频默认截取居中 3 秒。
- `start`、`middle`、`end`：从长视频开头、居中或结尾截取 3 秒。
- `timelapse`：把整段长视频压缩为 3 秒延时效果。

使用 `--audio mute` 可移除原始音频。

## 输出与导入

每次运行生成：

- `<name>.jpg`：封面图片
- `<name>.mov`：动态资源
- `<name>.manifest.json`：共享标识与转换信息

JPG 和 MOV 是一对资源。请在 macOS「照片」中一次导入两者，再通过 iCloud Photos 同步，或从「照片」App 通过 AirDrop 发送到 iPhone。直接从 Finder 或「文件」App 发送两个原始文件，不会在 iPhone 上创建 Live Photo 资产。

## 实现方式

`ffmpeg` 负责生成静态图与 MOV。内置 Swift helper 使用 AVFoundation 保留 H.264 视频与可选 AAC 音频，并写入 QuickTime 内容标识和 `com.apple.quicktime.still-image-time` 定时元数据轨；JPG 则写入相同的 Apple MakerNote 内容标识。

## 许可证

[MIT](LICENSE)
