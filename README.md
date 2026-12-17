# AutolivePhoto

macOS 环境下用于将图片 / 视频转换为 **Apple Live Photo（iPhone 实况照片）** 的工具集成项目。

## 目录结构

```text
.
├── .agents/skills/auto-pic/ # 对话一键生图转实况 Skill（/auto-pic，无需 API Key）
├── live-photo-maker/        # macOS 原生 Swift 桌面应用（支持视频与静态图 6 款模板）
├── make-live-photo/         # Python + AVFoundation 实况图转换工具 / Skill（图集或视频转 Live Photo）
├── wallpaper-pack/          # 壁纸 SKU 打包器（一条图/视频 → iOS 实况对 + 安卓 mp4 + 静态多尺寸 + manifest）
├── live-wallpaper-ios/      # iOS 实况壁纸 App（内置壁纸库 + 用自己照片本机生成实况 / 真实预览 / 一键保存相册 / 锁屏 4 步引导，Xcode 工程）
├── templates/               # 共享场景底图模板库、分类配置与灵感池（随 Git 同步）
├── docs/                    # 需求文档（PRD）
├── input/                   # 本地输入素材目录（已加入 .gitignore）
└── output/                  # 本地导出实况图目录（已加入 .gitignore）
```

## 上游项目与致谢

本项目整合了以下两个 MIT 开源项目：

1. **[ylongw/live-photo-maker](https://github.com/ylongw/live-photo-maker)**（位于 [`live-photo-maker/`](live-photo-maker/)）
   - 原生 Swift macOS 应用，无需 Xcode，通过 `live-photo-maker/build.sh` 即可使用 Command Line Tools 编译打包。
   - **视频模式**：支持时间轴裁剪、封面帧选择、自动色彩增强、0.5× 慢动作、HDR 导出，并内置「小红书 XHS」导出预设。
   - **静态图转实况模式（新增）**：支持直接拖入 JPG/PNG/HEIC/WebP 静态图，按场景分类提供动态模板（当前内置「美食 / 食堂」6 款微动模板，并预留「对镜自拍」分类），支持纯本地 CoreImage 零成本实时预览与一键批量导出 6 套实况文件 / 批量存入「照片」App，也可按需配置 `GEMINI_API_KEY` 启用 Gemini 图生视频增强。
2. **[nicing/make-live-photo](https://github.com/nicing/make-live-photo)**（位于 [`make-live-photo/`](make-live-photo/)）
   - 基于 Python 与 Swift（AVFoundation）的命令行工具，可将有序图片序列或视频封装为符合 Apple Photos 规范的 Live Photo 配对资源。

## 本地快速使用

### 1. 编译运行 `LivePhotoMaker.app`（换新电脑拉取后也只需跑一次）

由于 `.gitignore` 已忽略编译产物 `*.app/`，在另一台 Mac 拉取仓库后先安装命令行工具（如未安装过：`xcode-select --install`），再执行一次编译即可打开使用：

```bash
cd live-photo-maker
./build.sh
open LivePhotoMaker.app
```

> 如本机存在多版本 macOS SDK 导致 `xcrun --show-sdk-path` 与 `swiftc` 版本不一致，可在 `build.sh` 中显式指定匹配的 SDK（例如 `MacOSX15.5.sdk`）。
> 如需在另一台 Mac 上使用 Gemini AI 图生视频增强，在界面右上角 **「API Key 设置」** 中重新填写一次 `GEMINI_API_KEY` 即可（密钥仅保存在本机，不会上传到仓库）。

### 2. 使用 `make-live-photo` 命令行转换

```bash
python3 make-live-photo/scripts/make_live_photo.py \
  input/your_photo.jpg \
  --output-dir output \
  --name demo-live
```

### 3. 对话一键生图转实况 Skill（`/auto-pic`）

仓库内置 `.agents/skills/auto-pic/` Skill，可直接利用 Antigravity 对话内置生图能力（无需自备外部生图 API Key）配合 `templates/` 模板库自动出图并转为小红书规格实况照片。

- **在 Antigravity 当前仓库工作区使用**：拉取仓库并打开本目录即可自动识别 `/auto-pic`（也可直接说“用 `/autoPic` 随机出 2 张减脂餐实况”）。
- **在 WorkBuddy 中使用**：WorkBuddy 只读取 `~/.workbuddy/skills/`（用户级）或 `<项目>/.workbuddy/skills/`（项目级）下的 Skill，**不读取 `.agents/skills/` 或 `~/.gemini/config/skills/`**。本仓库已提供项目级链接 `.workbuddy/skills/auto-pic -> ../../.agents/skills/auto-pic`，用 WorkBuddy 打开本仓库后新开一个会话即可识别 `/auto-pic`。
- **⚠️ 生成媒体绝不入库**：Skill 产出的中间图与实况图只会写入已被忽略的 `input/`、`output/`（或仓库外临时目录），`generated-images/` 也已在 `.gitignore` 兜底。**不要使用 `git add .` / `git add -A`，不要提交或推送生成图**，否则仓库体积会失控。需要同步的只有代码、文档和 `templates/` 下的模板参考图。
- **无工作区全局使用（新电脑只需跑一次）**：
  ```bash
  ./.agents/skills/auto-pic/scripts/install_global.sh
  ```
  该脚本会同时链接到 `~/.gemini/config/skills/auto-pic`（Gemini/Antigravity）和 `~/.workbuddy/skills/auto-pic`（WorkBuddy）。安装后需重启/新开会话才能出现在 Skill 列表中。

### 4. 壁纸 SKU 打包工具（`wallpaper-pack`）

把一张图或一段视频打成可直接售卖的壁纸编号包（`<output-dir>/<sku>/`）：`ios/` 实况照片配对（jpg + mov，同 UUID + mebx）、`android/` 无声循环 mp4、`static/` 锁屏 / 主屏 / 平板静态壁纸、`preview/`、`manifest.json` 与买家 `使用说明.txt`，并自动校验实况标识与 mp4 规格。

```bash
# 图片输入（motion 模板）
./wallpaper-pack/run_wallpaper_pack.sh \
  --input input/canteen/01_canteen_211_lunch.jpg --sku 000252 --title "暖光雪雾" --motion steaming

# 视频输入（AI 图生视频成片，自动居中裁成 3s 竖屏）
./wallpaper-pack/run_wallpaper_pack.sh \
  --input path/to/clip.mp4 --sku 000253 --title "雪球爱心"
```

产物默认写入已被忽略的 `output/wallpaper_packs/<sku>/`；参数、产物结构、iOS/Android 交付衔接与性能说明见 [`wallpaper-pack/README.md`](wallpaper-pack/README.md)。

### 5. iOS 实况壁纸最小 App（`live-wallpaper-ios`）

配合 `wallpaper-pack` 的 iOS 端最小闭环（Xcode 工程，iOS 17+）：内置编号壁纸库自动发现包内编号包 → `PHLivePhotoView` 预览真实实况 → 仅申请「添加照片」权限把 `jpg + mov` 写入相册实况 → 保存成功弹出 4 步锁屏动态壁纸引导。**v1.1 起支持「用自己的照片做动态壁纸」**：首页入口 → 系统选图 → 6 款镜头动效（手持呼吸 / 拉焦 / 热气 / 缓慢推近 / 暖阳 / 推近定格）→ 本机 CoreImage 渲染并封装实况配对 → 自动进入预览与保存，全程不联网、不上传照片。无内购与网络请求。

```bash
# 首次：把 wallpaper-pack 产出的编号包同步进 App 资源（生成媒体留在 output/，不入库）
./live-wallpaper-ios/scripts/sync_packs.sh
open live-wallpaper-ios/LiveWallpaper.xcodeproj   # 选择 LiveWallpaper scheme；真机需先选 Signing Team

# 打未签名 IPA（Release arm64，自动打入当前已同步的壁纸包）
./live-wallpaper-ios/scripts/package_ipa.sh       # 输出 output/ipa/LiveWallpaper-unsigned.ipa
```

未签名 IPA 需用 Sideloadly / AltStore 以 Apple ID 重签后安装，或在 Xcode 选 Team 后真机运行 / Archive 导出已签名包。详情（壁纸包同步、IPA 打包、目录结构、模拟器验证结果、StoreKit 与远程下发下一步）见 [`live-wallpaper-ios/README.md`](live-wallpaper-ios/README.md)。

详细参数说明请参考 [`live-wallpaper-ios/README.md`](live-wallpaper-ios/README.md)、[`wallpaper-pack/README.md`](wallpaper-pack/README.md)、[`make-live-photo/README.zh-CN.md`](make-live-photo/README.zh-CN.md)、[`live-photo-maker/README.md`](live-photo-maker/README.md) 与 [`.agents/skills/auto-pic/SKILL.md`](.agents/skills/auto-pic/SKILL.md)。
