# live-wallpaper-ios — 实况壁纸最小 iOS App

配合根目录 [`wallpaper-pack`](../wallpaper-pack/) 的 iOS 端最小闭环：**内置编号壁纸库 + 用自己的照片本机生成实况壁纸 → 真实实况预览 → 一键写入相册实况照片 → 自动弹出 4 步锁屏动态壁纸引导**。不含内购与网络请求，选图、渲染、封装全部在本机完成，包体轻、权限干净，适合先验证内容与转化，或作为后续付费版本的底座。

## 已实现

- **壁纸库**：自动扫描 App 包内 `Packs/<sku>/manifest.json`（按 SKU 排序），顶部胶囊切换；无素材时显示空状态与同步提示。
- **用自己的照片生成实况（v1.1 新增）**：首页「用自己的照片做动态壁纸」入口 → 系统照片选择器选一张图 → 6 款镜头动效（手持呼吸 / 拉焦 / 热气 / 缓慢推近 / 暖阳 / 推近定格）→ 本机渲染 3 秒 1080×2340 视频并封装实况配对 → 自动插入壁纸列表首位，直接进入真实预览与保存流程。详见下一节。
- **真实实况预览**：`PHLivePhotoView` 通过 `PHLivePhoto.request(withResourceFileURLs:)` 加载包内 `jpg + mov`，不是普通视频播放器；加载后自动播放一次，支持长按回放。
- **保存到相册**：只申请 `addOnly`（`NSPhotoLibraryAddUsageDescription`），`PHAssetCreationRequest` 在同一请求里写入 `.photo` + `.pairedVideo`，确保系统识别为一张实况照片。
- **保存成功**：触觉反馈 + 弹出结果页（已保存横幅、完整 4 步锁屏引导、播放贴士、「知道了」按钮）；页面内也保留成功横幅与高亮引导卡。
- **权限被拒**：弹窗说明原因，并提供「去设置」跳转系统设置。
- **其他**：深色界面、程序生成的 App 图标（`scripts/make_icon.swift`）、仅 iPhone 竖屏、最低 iOS 17。

## 用自己的照片生成实况（App 内）

首页入口卡片「用自己的照片做动态壁纸」打开面板，按两步操作：

1. **选择照片**：`PhotosPicker` 调用系统照片选择器（不申请完整相册读取权限，只把选中的这一张交给 App），支持 JPG / PNG / HEIC。选图后 `SourcePhotoPreparer` 自动应用 EXIF 方向、限制长边 4096px 并落成临时 JPEG，界面显示 9:19.5 手机比例缩略图，可随时「更换照片」。
2. **选择镜头动效**：2 列 6 张卡片，与 macOS 版 `ImageLiveRenderer` 同款算法（CoreImage + AVFoundation，本机执行）：

| rawValue | 名称 | 效果 | 封面位置 |
|---|---|---|---|
| `handheld` | 手持呼吸 | 极轻微手持晃动与呼吸缩放 | 50% |
| `focus_pull` | 拉焦 | 前 0.58 秒由虚变实，焦点落到主体 | 85% |
| `steaming` | 热气 | 手持呼吸 + 淡淡上升蒸汽 + 局部热浪抖动 | 50% |
| `zoom_in` | 缓慢推近 | 像手持一样缓缓靠近，末尾自动对焦 | 80% |
| `sunlight` | 暖阳 | 暖光扫过 + 曝光与色温起伏 | 50% |
| `dolly_hold` | 推近定格 | 前 65% 轻轻推近，随后稳稳定格 | 85% |

点「生成实况壁纸」后显示进度条（视频渲染 0–78% → 封面 86% → 封装 97% → 100%），完成自动关闭面板并把作品插到壁纸列表最前（标签「我的实况」），之后与内置壁纸共用同一套预览、保存、4 步锁屏引导。

**输出规格**：`1080 × 2340`（按 9:19.5 居中裁切，适配 iPhone 锁屏）、3 秒、30 fps、H.264（约 8 Mbps，实测 MOV 2.8–4.5 MB / 封面 JPG ≈ 0.5 MB）、无音轨；封面 `MakerApple 17` 与视频 `quicktime.content.identifier` 写入同一 UUID，并带 `mebx`（`mdta/com.apple.quicktime.still-image-time`）关键帧时间轨，与 `wallpaper-pack` 产物格式一致。

**边界与说明**：

- 生成流水线：`SourcePhotoPreparer`（选图整理）→ `LocalLiveRenderer`（逐帧渲染 MOV + 封面 CGImage）→ `LivePhotoPairWriter`（JPEG + MOV 封装为实况配对）→ `LivePhotoStudio`（串联并产出 `WallpaperPack(isCustom: true)`）。
- 全程离线，不上传照片；生成进度回调、取消（关闭面板 / 离开页面）会中止编码并清理临时目录。
- 当前为**固定居中裁切**，暂不能手动拖动构图；自定义作品保存在临时目录，**重启 App 后不保留**（内置编号包不受影响）。
- 只做镜头级微动，做不出参考账号那种角色叙事动效（例如抛雪球、雪花聚成爱心）；那类效果需先在电脑端图生视频再走 `wallpaper-pack` 打包。
- 调试启动参数（仅 `#if DEBUG`，Release 不含）：`-opencreate` 直接打开选图面板；`-autogenerate` 用包内样例图自动生成；`-autogenerate -autotemplate focus_pull` 指定模板；搭配 `-autosave` 会在生成后自动保存并弹出结果页。

## 运行

环境：Xcode 26+、iOS 17+ 模拟器或真机。首次先同步样例包（一次）：

```bash
./live-wallpaper-ios/scripts/sync_packs.sh
open live-wallpaper-ios/LiveWallpaper.xcodeproj
```

选择 `LiveWallpaper` scheme 运行即可。真机运行前在 Signing & Capabilities 选择自己的 Team（工程里 `DEVELOPMENT_TEAM` 为空，Bundle ID 为 `com.livephotomaker.wallpaper`，可自行修改）。

命令行编译：

```bash
xcodebuild -project live-wallpaper-ios/LiveWallpaper.xcodeproj \
  -scheme LiveWallpaper -configuration Debug \
  -destination 'generic/platform=iOS Simulator' build
```

模拟器自动化验证（仅 Debug，Release 产物不包含这些参数）：`-autosave` 自动保存当前壁纸并弹出结果页；`-opencreate` 直接打开选图面板；`-autogenerate` 用样例图跑通选图 → 生成；`-autotemplate <rawValue>` 指定模板；`-autogenerate -autosave` 验证生成后自动保存。

```bash
xcrun simctl privacy booted grant photos-add com.livephotomaker.wallpaper
xcrun simctl launch booted com.livephotomaker.wallpaper -autosave
xcrun simctl launch booted com.livephotomaker.wallpaper -autogenerate -autotemplate focus_pull
xcrun simctl launch booted com.livephotomaker.wallpaper -autogenerate -autosave
```

## 打包 IPA（分发给测试 / 买家前先重签）

```bash
./live-wallpaper-ios/scripts/package_ipa.sh                  # 输出 output/ipa/LiveWallpaper-unsigned.ipa
./live-wallpaper-ios/scripts/package_ipa.sh -o ~/Desktop/实况壁纸.ipa
```

- 脚本以 `Release` + `generic/platform=iOS` + `CODE_SIGNING_ALLOWED=NO` 构建 arm64 真机 App，自动打入 `Resources/Packs/` 里当前已同步的全部编号包（打之前先跑 `sync_packs.sh` 更新素材），封装为 `Payload/LiveWallpaper.app` 并校验可执行文件、包内素材数量、未签名状态、架构与体积。
- 产物默认写入 `output/ipa/`（已在 `.gitignore` 中，IPA 不入库），每次打包覆盖；脚本同时输出 Bundle ID、版本、最低系统与包内素材数。
- **未签名 IPA 不能直接装到非越狱 iPhone**，需要重新签名（任选其一）：
  1. **Sideloadly**（Windows / macOS）：把 IPA 拖进去，填自己的 Apple ID，数据线安装；免费账号每 7 天需重签一次，付费开发者账号 1 年。
  2. **AltStore**：电脑端 AltServer 安装后手机端续签。
  3. **Xcode**：`open live-wallpaper-ios/LiveWallpaper.xcodeproj`，在 Signing & Capabilities 选择 Team 后直接真机运行；或 Product → Archive → Distribute App → Development / Ad Hoc 导出已签名 IPA。
- 如需正式上架，用 Xcode Archive 走 App Store Connect 流程，Bundle ID 为 `com.livephotomaker.wallpaper`（可在工程配置里修改）。

## 添加 / 更新壁纸包

先用 `wallpaper-pack` 生成编号包，再同步进 App 资源目录：

```bash
# 1) 生成壁纸编号包（图片模板或视频输入均可）
./wallpaper-pack/run_wallpaper_pack.sh \
  --input input/canteen/01_canteen_211_lunch.jpg --sku 000252 --title "暖光雪雾" --motion steaming

# 2) 同步 output/wallpaper_packs 下全部编号包
./live-wallpaper-ios/scripts/sync_packs.sh

# 或指定源目录 / 只同步部分编号
./live-wallpaper-ios/scripts/sync_packs.sh /path/to/wallpaper_packs 000252
```

- 脚本只复制 App 需要的 `manifest.json` + `ios/<sku>.jpg` + `ios/<sku>.mov`（带实况标识的配对文件），并把 `source.input` 改成文件名，避免把开发机绝对路径带进 App 包。
- 同步结果写入 `LiveWallpaper/Resources/Packs/`，该目录**已被 `.gitignore` 忽略**，生成媒体不进入仓库；重新编译安装后 App 会自动发现新包。
- App 只依赖 manifest 的 `sku`、`title`、`files.ios_still`、`files.ios_video`、`video.duration/width/height/fps`，其余字段会被忽略，可直接指向 `wallpaper-pack` 的原始输出目录。

## 目录结构

```text
live-wallpaper-ios/
├── LiveWallpaper.xcodeproj/          # 单 target 工程 + 共享 scheme
├── LiveWallpaper/
│   ├── LiveWallpaperApp.swift
│   ├── Models/
│   │   ├── WallpaperPack.swift       # manifest 解码 + Packs 自动发现 + 自定义标记
│   │   └── ImageMotionTemplate.swift # 6 款镜头动效（名称/图标/说明/封面位置）
│   ├── Services/
│   │   ├── LivePhotoSaver.swift      # add-only 权限 + 实况写入 PhotoKit
│   │   ├── LocalLiveRenderer.swift   # CoreImage 逐帧渲染 MOV + 封面帧（iOS 版）
│   │   ├── LivePhotoPairWriter.swift # 封面 JPG + MOV 封装（同 UUID + mebx）
│   │   ├── LivePhotoStudio.swift     # 本机生成流水线（源图 → WallpaperPack）
│   │   └── SourcePhotoPreparer.swift # 选图整理：方向/尺寸归一 + 临时 JPEG
│   ├── Support/Theme.swift
│   ├── Views/
│   │   ├── RootView.swift            # 主界面 + 入口卡片 + 保存结果 sheet
│   │   ├── CreateLivePhotoView.swift # 选照片 + 选镜头动效 + 生成进度面板
│   │   ├── LivePhotoPreview.swift    # PHLivePhotoView 封装
│   │   └── SetupGuideView.swift      # 4 步锁屏引导 + 播放贴士
│   ├── Assets.xcassets/              # AppIcon / AccentColor
│   └── Resources/Packs/              # 同步脚本写入（git 忽略）
├── scripts/
│   ├── sync_packs.sh                 # 同步壁纸包到 App 资源
│   ├── package_ipa.sh                # 打未签名 IPA（自动打入已同步壁纸包 + 校验）
│   └── make_icon.swift               # 生成 1024 App 图标
└── README.md
```

## 锁屏引导文案依据

- iOS 17 及以上（含 iOS 26）：在「照片」App 查看实况照片 → 分享 → 用作墙纸 → 打开左下角「实况」/ 播放按钮 → 添加 → 设为墙纸组合 / 自定主屏幕。
- 动态效果只在**锁定屏幕**播放，主屏幕显示静态封面；每次点亮或唤醒屏幕播放一遍后停在封面，不循环。
- 低电量模式、或「辅助功能 → 动态效果 → 减弱动态效果」开启时，动态壁纸会被暂停。
- 备选路径：「设置 → 墙纸 → 添加新墙纸 → 照片 → 实况照片」，选图后同样要打开播放按钮。
- App 无法替用户设置系统壁纸，最后一步必须由用户在系统界面完成；对用户与审核都按「保存 + 引导」表述，不要宣称一键设置。

## 验证记录（2026-12-17）

- Debug、Release（simulator）、Release（device arm64，`CODE_SIGNING_ALLOWED=NO`）均 `BUILD SUCCEEDED`，Swift 源码 0 警告 / 0 错误（仅 Xcode 的 AppIntents 元数据跳过提示）。
- 预授权 `photos-add` 后的保存实测：
  - **iPhone 17 Pro · iOS 26.3**：启动后 `PHLivePhotoView` 正常显示实况；保存后相册资产数 +1（最新 `IMG_0012.JPG` + `IMG_0012.MOV`）；Photos 数据库 `ZKINDSUBTYPE=2`、`ZPLAYBACKSTYLE=3`、`1080×2340`；写入的 `IMG_0012.MOV` 仍保留 `mebx` 轨与原 UUID `F0A0AA0D-DBC5-45C7-BE61-3089120C55A8`；系统「照片」App 图库计数同步 +1。
  - **iPhone 16 Pro · iOS 18.4**：同样保存成功，资产数 6 → 7，`ZKINDSUBTYPE=2`、`ZPLAYBACKSTYLE=3`、`1080×2340`，结果页渲染正常。
- 本地验证截图位于 `output/ios_app_preview/`（已忽略，未入库）：`home.png`、`sheet2.png`（iOS 26.3），`sheet_ios18.png`（iOS 18.4）。
- `scripts/package_ipa.sh` 实测产出 `output/ipa/LiveWallpaper-unsigned.ipa`：7.9 MB、arm64、`com.livephotomaker.wallpaper` 1.1 (2)、最低 iOS 17.0、含 2 个样例包、0 Swift 告警；`unzip -t` 通过，无 `__MACOSX`，`codesign -dv` 确认为未签名。
- **v1.1 自定义生成实测（2026-12-17）**：
  - 编译：Debug（simulator）、Release（simulator）、Release（device arm64）均 `BUILD SUCCEEDED`，Swift 源码 0 警告；Release 二进制中 `-autosave` / `-autogenerate` / `-opencreate` / `-autotemplate` 调试参数出现次数为 0。
  - 6 款模板逐一运行 `-autogenerate -autotemplate <raw>`：`handheld` / `focus_pull` / `steaming` / `zoom_in` / `sunlight` / `dolly_hold` 全部生成成功，MOV 约 2.8–4.5 MB、JPG ≈ 0.5 MB（1080×2340），每张整体约 2.7–3.5 秒（模拟器，含 App 启动与 0.35 秒调试延迟）。
  - 元数据：`still.jpg` 与 `video.mov` 写入同一 UUID（实测 `4CCFCDB1-E8D4-4AB6-95B1-47A3601D66CA`）；MOV 内含 `mebx` 与 `mdta/com.apple.quicktime.still-image-time` 轨。
  - **iPhone 17 Pro · iOS 26.3**：`-autogenerate -autosave` 全链路通过，相册资产 12 → 13，新增 `IMG_0013.JPG` 为 `ZKINDSUBTYPE=2`、`ZPLAYBACKSTYLE=3`、`1080×2340`，对应 `IMG_0013.MOV` 保留 `mebx` 轨，结果页显示「热气 · 我的实况」；截图 `home_v11.png`、`create_empty.png`、`create_progress.png`、`create_done.png`、`create_saved.png`、`tpl_sunlight.png`、`tpl_focus_pull.png`。
  - **iPhone 16 Pro · iOS 18.4**：`-autogenerate` 生成成功（still 494 KB / video 3205 KB），面板与预览正常。
  - 已知限制：自定义作品仅保存在本次运行的临时目录，重启不保留；固定 9:19.5 居中裁切，暂无手动构图。

## 上线 / 商业化下一步

1. **内容与远程下发**：把 Packs 从安装包迁到对象存储，按 manifest 下载到 Caches，校验文件完整性与 UUID 后再允许保存；包内样例仅作演示。
2. **StoreKit 2 内购**：单个编号、会员订阅或兑换码；购买成功后解锁下载并复用同一保存流程，监听 `Transaction.updates` 并支持恢复购买。数字内容按 App Store 规则需走 IAP。
3. **上架准备**：填写签名 Team；App 隐私标签（仅「照片添加」、不收集数据）；审核备注说明「不会自动修改壁纸，由用户通过系统照片 App 完成设置」；截图与关键词；国内区需 ICP 备案。
4. **体验增强**：自定义作品持久化（写入 Application Support 并支持作品库 / 删除）、选图后拖动构图与缩放、时长/分辨率选项、已保存状态持久化（`@AppStorage`）、下载与离线管理、多语言、iPad 适配，以及真机验证生成耗时、`PHLivePhotoView` 长按手感与不同 iOS 版本的系统文案差异。
