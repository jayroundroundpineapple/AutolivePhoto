# wallpaper-pack — 壁纸 SKU 打包器

把一个**图片**或一段**视频**（例如 AI 图 / 图生视频成片）一键打包成可直接售卖、交付的壁纸 SKU 文件夹：

- `ios/`：Apple 实况照片配对素材（`jpg + mov`，同一 UUID 内容标识 + `mebx` still-image-time 轨道），iOS App 拿到后可直接用 `PHAssetCreationRequest` 写入相册；
- `android/`：H.264、无声、faststart 的 `mp4`（3 秒循环，供 Android / HarmonyOS 动态壁纸使用）；
- `static/`：手机锁屏、手机主屏（虚化）、平板三张静态壁纸；
- `preview/`：预览视频 + 封面图；
- `manifest.json`：编号、标题、源素材、内容标识、文件清单和自动校验结果；
- `使用说明.txt`：给买家的 iOS / Android 设置教程与常见问题。

底层复用 `live-photo-maker/LivePhotoMaker` 的渲染与封装核心（`ImageLiveRenderer` / `LivePhotoCreator`），不修改原 App 行为。

## 快速开始

```bash
# 图片 → 动态壁纸包（默认 handheld 模板，3s，1080x2340）
./wallpaper-pack/run_wallpaper_pack.sh \
  --input input/canteen/01_canteen_211_lunch.jpg \
  --sku 000252 --title "暖光雪雾" --motion steaming

# 视频 → 动态壁纸包（AI 图生视频成片，居中裁 3s，超长自动截取中段）
./wallpaper-pack/run_wallpaper_pack.sh \
  --input path/to/clip.mp4 \
  --sku 000253 --title "雪球爱心"

# 只出安卓 / 鸿蒙 mp4 + 静态图
./wallpaper-pack/run_wallpaper_pack.sh \
  --input input/canteen/01_canteen_211_lunch.jpg --sku 000252 --formats android,static

# 自定义输出目录与自动增强
./wallpaper-pack/run_wallpaper_pack.sh \
  --input input/home_cooking/02_home_herbal_tea_kettle.jpg --sku 000254 \
  --motion sunlight --auto-enhance --fps 24 --bitrate 6000000 \
  --output-dir output/wallpaper_packs
```

运行成功后 stdout 输出一份 JSON 摘要（`sku`、`pack_dir`、`content_identifier`、`files`、`checks`），便于脚本或 Skill 解析。产物默认写到 `output/wallpaper_packs/<sku>/`（`output/` 已被 `.gitignore` 忽略，不会进仓库）。

## 参数

| 参数 | 说明 |
|---|---|
| `--input, -i <path>` | **必填**。图片：`jpg/jpeg/png/heic/heif/webp/tif/tiff/bmp`；视频：`mov/mp4/m4v` |
| `--sku <id>` | SKU / 编号，如 `000252`；省略时用输入文件名 |
| `--title <text>` | 标题，写入 `manifest.json` 与 `使用说明.txt` |
| `--motion <id>` | 仅图片输入：`handheld` / `focus_pull` / `steaming` / `zoom_in` / `sunlight` / `dolly_hold`（默认 `handheld`） |
| `--duration <sec>` | 动态时长，限制在 `1.0...3.0`（默认 `3.0`，符合实况照片规格） |
| `--size <WxH>` | 竖屏输出尺寸，自动取偶数（默认 `1080x2340`，即 9:19.5） |
| `--fps <24\|30>` | 输出帧率（默认 `30`） |
| `--bitrate <bps>` | H.264 平均码率（默认 `8000000`，即 3s 约 3MB） |
| `--trim <start\|middle\|end>` | 仅视频输入：源视频比目标时长长的截取位置（默认 `middle`） |
| `--cover <0...1>` | 关键帧（封面）位于片长的比例；图片默认取模板的 `coverFraction`，视频默认 `0.30` |
| `--anchor-x <0...1>` | 图片裁切水平锚点（默认居中 `0.5`） |
| `--anchor-y <0...1>` | 图片裁切垂直锚点，`0` 保留顶部、`1` 保留底部（默认 `0.5`） |
| `--auto-enhance` | 仅图片输入：先用 CoreImage 自动校色再渲染（视频与静态图同步套用） |
| `--formats <list>` | `all`（默认）或逗号组合：`ios,android,static` |
| `--pvt` | 额外输出 `airdrop/<sku>.pvt`（jpg + mov + metadata.plist），供隔空投送 / iOS「文件」导入为实况；会同时强制生成 `ios/` 配对 |
| `--output-dir, -o <dir>` | 输出根目录（默认 `./output/wallpaper_packs`） |
| `--help, -h` | 查看帮助 |

## 产物结构

```text
output/wallpaper_packs/<sku>/
├── manifest.json                     # SKU 元数据 + 自动校验结果
├── 使用说明.txt                       # 买家设置教程（iOS + Android）
├── ios/
│   ├── <sku>.jpg                     # 实况照片静态帧（MakerApple 17 = 内容标识）
│   └── <sku>.mov                     # H.264 + mdta/com.apple.quicktime.still-image-time 轨道
├── airdrop/                          # 仅 --pvt 时生成
│   └── <sku>.pvt/                    # Live Photo 包：<sku>.jpg + <sku>.mov + metadata.plist
├── android/
│   └── <sku>.mp4                     # H.264(avc1) · yuv420p · 无音轨 · faststart · 3s 循环
├── static/
│   ├── lockscreen_1179x2556.jpg      # 手机锁屏
│   ├── homescreen_1179x2556.jpg      # 手机主屏（高斯虚化 + 压暗，图标更清晰）
│   └── tablet_1668x2388.jpg          # 平板
└── preview/
    ├── preview.mp4                   # Android mp4 的副本，用于笔记预览
    └── cover.jpg                     # 锁屏静态图副本，用作封面
```

`--formats` 只勾选部分时会省略对应目录（例如只出 `ios` 就只有 `ios/`、`manifest.json`、`使用说明.txt`）。

`manifest.json` 关键字段：

- `schema`: `autolive.wallpaper_pack/1`
- `sku` / `title` / `created_at`
- `source`: 输入文件、`kind`(image/video)、`motion`、`motion_applied`、`auto_enhance`、`cover_fraction`；视频输入额外有 `trim`、`clip_start`
- `video`: `width`、`height`、`fps`、`duration`、`codec`、`bitrate`、`cover_offset`、`content_identifier`
- `files`: 相对 `<sku>/` 的文件清单
- `checks`: 生成后自动校验结果（任意一项失败会直接报错退出，不会产出“看起来成功”的残包）
  - `ios_still_identifier_matches`：jpg 的 `MakerApple[17]` 与内容标识一致
  - `ios_video_has_still_image_time_track`：mov 带 `mebx` 定时元数据轨
  - `ios_video_identifier_matches`：mov 的 `com.apple.quicktime.content.identifier` 一致
  - `android_has_video` / `android_has_audio=false` / `android_size` / `android_codec=avc1` / `android_duration` / `android_fps`

## 交付与售卖衔接

**1）自有 App 交付（体验最好）**

- iOS：下载 `ios/<sku>.jpg` 与 `ios/<sku>.mov` → 写入相册：

  ```swift
  PHPhotoLibrary.shared().performChanges {
      let request = PHAssetCreationRequest.forAsset()
      let options = PHAssetResourceCreationOptions()
      request.addResource(with: .photo, fileURL: jpgURL, options: options)
      request.addResource(with: .pairedVideo, fileURL: movURL, options: options)
  }
  ```

  之后引导用户：照片 → 该实况照片 → 分享 → 用作墙纸 → 确认「实况」开启 → 设为锁定屏幕（系统不允许 App 替用户设墙纸，最后三步必须引导）。`Info.plist` 需要 `NSPhotoLibraryAddUsageDescription`。
- Android：下载 `android/<sku>.mp4` 到应用私有目录，用 Media3/ExoPlayer 在 `WallpaperService.Engine` 的 `Surface` 上循环播放，再通过 `WallpaperManager.ACTION_CHANGE_LIVE_WALLPAPER` 让用户一键设为壁纸。

**2）轻量网盘带货（零开发起步）**

将整个 `<sku>/` 目录（或其中的 `android/<sku>.mp4` + `static/` + `使用说明.txt`）上传网盘，下单后自动发货分享链接。Android / HarmonyOS 用户可直接用视频壁纸；iOS 用户需要把 `ios/` 下的实况对通过配套 App / 支持实况导入的工具写入相册（纯网盘无法自动完成）。

**3）无 App 时把实况送进 iPhone（--pvt，用于真机实测）**

- 生成：加 `--pvt`，得到 `airdrop/<sku>.pvt/`（内含已配对的 `<sku>.jpg`、`<sku>.mov` 与 `metadata.plist`）。
- 方式 A（隔空投送 `.pvt`）：Finder 里右键 `airdrop/<sku>.pvt` → 共享 → 隔空投送 → iPhone；到手后在「文件」里点开，或按文件名旁箭头选「存储到照片」，回「照片」确认带 LIVE 标志且长按会动。
- 方式 B（Mac「照片」导入，最稳）：把 `ios/<sku>.jpg` 和 `ios/<sku>.mov` **一起**拖进 Mac「照片」App，出现一张实况后，隔空投送到 iPhone，或靠 iCloud 照片同步。只发单个 jpg / mov、或用「文件」分别保存，都不会在手机上变成实况。
- 方式 C（兜底）：隔空投送 `android/<sku>.mp4` 到 iPhone，用 intoLive 等「视频转实况」App 的「动态壁纸」模式生成 1.8–3s 实况后再设为锁屏。

**4）上架/存储建议**

- 服务端只需存 `manifest.json` + `android/<sku>.mp4` + `static/*`（以及可选的 `ios/` 两个文件用于免转码交付），静态站 / 对象存储即可。
- 素材版权：避免明星肖像、动漫 / 游戏 IP、品牌 Logo 直接商用；原创角色与自有系列更稳。生成的 `output/` 目录不入库（已在 `.gitignore`）。

## 性能与构建

- 本机实测（M 系 Mac，1080×2340，3s，30fps，全量 ios+android+static）：
  - 图片输入：约 **1.5s / 包**（含 90 帧渲染、实况封装、mp4 重封装、3 张静态图）
  - 视频输入（2.5s 源）：约 **1.1s / 包**
- 首次运行或源码内容变化时编译一次（约 10s），之后按源码哈希缓存到 `~/.cache/autolivephoto/`，`git pull` / 切分支不再触发无谓重编；编译告警已静默，失败时才会输出日志尾部。

## 依赖与适用环境

- macOS 13+，Xcode Command Line Tools（`xcrun` / `swiftc`），仅使用系统框架（AVFoundation、CoreImage、ImageIO、Photos），不依赖 ffmpeg / exiftool。
- 动态时长遵循实况照片标准 1–3s；iOS 端动态仅锁屏生效（iOS 17 及以上，iPhone XS / XR 及以后机型），主屏幕显示静态帧；低电量模式或「减弱动态效果」会暂停动效——这些都已写入 `使用说明.txt` 的常见问题。
