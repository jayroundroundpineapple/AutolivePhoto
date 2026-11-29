# CLAUDE.md — Agent Developer Guide

> **Read this first.** Everything you need to be productive in < 5 minutes.

---

## What This Project Does

**LivePhotoMaker** is a macOS SwiftUI app: drop a video → trim clip → pick cover frame → adjust color → export as Apple Live Photo (HEIC + MOV pair with matching UUID, importable to Photos.app).

Key capabilities: HDR preservation (HLG/PQ), CIFilter color grading, slow motion 0.5×, portrait video layout, batch file queue.

---

## "I Want to Change X" — Quick Navigation

| What you want to change | File to open |
|------------------------|-------------|
| Add / rename a UI string | `Support/L10n.swift` |
| Add a new state variable | `App/AppState.swift` — add `@Published var ...` |
| Add business logic (export, file handling, enhance…) | `App/AppState.swift` |
| Change export pipeline (codec, preset, slow mo…) | `Services/VideoProcessor.swift` |
| Change Live Photo UUID / metadata stamping | `Services/LivePhotoCreator.swift` |
| Change color grade filters or add a new slider parameter | `Models/ColorGrade.swift` → then add slider row in `Views/ColorGradePanel.swift` |
| Add a new export setting (codec/resolution/fps…) | `Models/ExportSettings.swift` → then wire UI in `Views/ExportSettingsPanel.swift` |
| Change the color grade / auto enhance panel UI | `Views/ColorGradePanel.swift` |
| Change the export settings panel UI | `Views/ExportSettingsPanel.swift` |
| Change the file queue sidebar | `Views/SidebarView.swift` |
| Change the export button / progress bar | `Views/ExportActionsBar.swift` |
| Change the timeline scrubber | `Views/TimelineView.swift` |
| Change overall layout (portrait/landscape, which panels stack where) | `Views/ContentView.swift` |
| Change the top bar (file name, language toggle) | `Views/ContentView.swift` → `topBar` computed property |
| Change loop preview / slow mo / auto-enhance quick controls | `Views/ContentView.swift` → `quickControlsSection` |
| Change `GlassCard` appearance or `VisualEffectView` material | `Support/GlassComponents.swift` |
| Change platform presets (小红书 / 抖音 limits) | `Models/ExportSettings.swift` → `PlatformPreset.apply(to:)` |
| Change saved preset store (UserDefaults) | `Models/SavedPreset.swift` |
| Add a new language | `Support/L10n.swift` → add case to `AppLanguage`, add `t()` branches |
| Change HDR detection | `Services/VideoProcessor.swift` → `loadAsset()` |
| Change how thumbnails are generated | `Services/VideoProcessor.swift` → `ThumbnailGenerator` |
| Change app entry point / window config | `App/LivePhotoMakerApp.swift` |

---

## Directory Structure

```
LivePhotoMaker/
├── App/
│   ├── LivePhotoMakerApp.swift   — @main, WindowGroup, menu commands
│   └── AppState.swift            — ObservableObject: ALL state + ALL business logic
│
├── Views/
│   ├── ContentView.swift         — thin layout shell; switches portrait/landscape
│   ├── SidebarView.swift         — file queue sidebar (drag-in, click-to-switch, context menu)
│   ├── ColorGradePanel.swift     — color grade panel + individual slider rows
│   ├── ExportSettingsPanel.swift — codec/resolution/fps/HDR/audio/platform presets
│   ├── ExportActionsBar.swift    — progress bar + Save to Photos / Create Live Photo buttons
│   ├── VideoPlayerView.swift     — AVPlayerView (NSViewRepresentable)
│   └── TimelineView.swift        — timeline strip with cover handle + trim handles
│
├── Models/
│   ├── ColorGrade.swift          — ColorGrade struct + CIFilter pipeline (10 params + isIdentity)
│   ├── ExportSettings.swift      — ExportSettings struct + Codec/Resolution/Quality/FPS enums
│   │                               + PlatformPreset enum (.custom / .xiaohongshu / .douyin)
│   ├── FileQueueItem.swift       — FileQueueItem struct (url: URL, displayName: String)
│   └── SavedPreset.swift         — SavedPreset struct + PresetStore (UserDefaults)
│
├── Services/
│   ├── VideoProcessor.swift      — exportVideo(), loadAsset(), extractCoverFrame(),
│   │                               buildSlowMotionComposition(), ThumbnailGenerator
│   └── LivePhotoCreator.swift    — createLivePhoto(), importToPhotos(),
│                                   writeImageWithContentIdentifier(), writeVideoWithContentIdentifier()
│
└── Support/
    ├── L10n.swift                — L10n singleton, AppLanguage enum, all bilingual strings
    └── GlassComponents.swift     — GlassCard view, VisualEffectView (NSViewRepresentable)
```

---

## Architecture: AppState is the Brain

`AppState: ObservableObject` holds **everything**. Views are dumb — they read `app.*` and call `app.*()`.

```
ContentView
  @StateObject var app = AppState()
  └── passes app to sub-views as @ObservedObject
        SidebarView(app:)
        ColorGradePanel(app:)
        ExportSettingsPanel(app:)
        ExportActionsBar(app:)
        TimelineView(…bindings into app…)
```

**Adding a feature:**
1. Add `@Published var myFeatureEnabled = false` to `AppState`
2. Add the logic method `func doMyFeature() { … }` to `AppState`
3. Wire the toggle in the appropriate View file
4. If it affects export, pass it through `AppState.exportLivePhoto()` → `VideoProcessor.exportVideo()`

---

## Data Flow (full pipeline)

```
User drops video / clicks Open
  → AppState.loadVideoContent(url:)
      → VideoProcessor.loadAsset()  — detect HDR, duration
      → AVPlayer(url:)              — player for preview
      → ThumbnailGenerator          — timeline strip thumbnails
      → isPortraitVideo detection   — auto-switches layout

User trims clip, picks cover, adjusts color grade / slow motion

AppState.exportLivePhoto() or exportAndImportToPhotos()
  ├─ VideoProcessor.exportVideo(slowMotion: Bool, colorGrade:, autoFilterParams:)
  │    ├─ if slowMotion: buildSlowMotionComposition()
  │    │    → AVMutableComposition.scaleTimeRange(×2 duration = 0.5× speed)
  │    ├─ resolveAVPreset() → pick AVAssetExportPreset*
  │    └─ exportWithExportSession()
  │         → if grade: AVMutableVideoComposition(applyingCIFiltersWithHandler:)
  │         → AVAssetExportSession.export()
  │
  ├─ AVAssetImageGenerator.image(at: coverTime)
  │    → ColorGrade.apply(to: CGImage, autoParams:)  — graded cover frame
  │
  └─ LivePhotoCreator.createLivePhoto(coverImage:, videoURL:, coverOffset:)
       ├─ writeImageWithContentIdentifier()
       │    → CGImageDestination + kCGImagePropertyMakerAppleDictionary["17"] = UUID
       └─ writeVideoWithContentIdentifier()
            → AVAssetWriter + com.apple.quicktime.content.identifier = UUID
                            + still-image-time = coverOffset (float32, seconds)
```

---

## Key Technical Facts

| Topic | Detail |
|-------|--------|
| HDR cover frame | `AVAssetImageGenerator` + `dynamicRangePolicy = .matchSource` (macOS 15+); `kCGImageDestinationOptimizeColorForSharing = false` |
| Live Photo UUID in HEIC | `kCGImagePropertyMakerAppleDictionary` key `"17"` |
| Live Photo UUID in MOV | QuickTime metadata `com.apple.quicktime.content.identifier` |
| still-image-time | Float32, seconds from **trimmed clip start** (not original asset). Enables "Make Key Photo". Doubles when slowMotion=true |
| Slow motion export | `AVMutableComposition.scaleTimeRange(_:toDuration:)` — [start,end] → 2× duration |
| Slow motion preview | `player.playImmediately(atRate: 0.5)` in loop preview |
| Color grade thread safety | `CIFilter` not thread-safe → serialize to `[(name:String, params:[String:Any])]`, recreate per frame in AVVideoComposition handler |
| Loop preview | `addBoundaryTimeObserver` at endTime; loops back to startTime |
| Loop preview persistence | `isLoopPreview` preserved across file switches; restarted after new file loads |
| Passthrough preset + grade | `AVAssetExportPresetPassthrough` cannot have `videoComposition`; auto-upgrades to `HighestQuality` |
| Platform presets | XHS: H.264, SDR, ≤1080p, ≤2.8s original (×2 if slowMo). Douyin: Live Photo not natively displayed |

---

## Compile Command (no Xcode needed)

```bash
cd ~/Documents/dec/live-photo-maker

swiftc -sdk /Library/Developer/CommandLineTools/SDKs/MacOSX15.4.sdk \
  -target arm64-apple-macos13.0 -swift-version 5 -parse-as-library -O \
  -framework SwiftUI -framework AVFoundation -framework AVKit \
  -framework Photos -framework CoreGraphics -framework AppKit \
  -framework UniformTypeIdentifiers \
  LivePhotoMaker/App/LivePhotoMakerApp.swift \
  LivePhotoMaker/App/AppState.swift \
  LivePhotoMaker/Support/L10n.swift \
  LivePhotoMaker/Support/GlassComponents.swift \
  LivePhotoMaker/Models/ColorGrade.swift \
  LivePhotoMaker/Models/ExportSettings.swift \
  LivePhotoMaker/Models/FileQueueItem.swift \
  LivePhotoMaker/Models/SavedPreset.swift \
  LivePhotoMaker/Services/VideoProcessor.swift \
  LivePhotoMaker/Services/LivePhotoCreator.swift \
  LivePhotoMaker/Views/VideoPlayerView.swift \
  LivePhotoMaker/Views/TimelineView.swift \
  LivePhotoMaker/Views/SidebarView.swift \
  LivePhotoMaker/Views/ColorGradePanel.swift \
  LivePhotoMaker/Views/ExportSettingsPanel.swift \
  LivePhotoMaker/Views/ExportActionsBar.swift \
  LivePhotoMaker/Views/ContentView.swift \
  -o /tmp/LivePhotoMaker_bin
```

Or: `./build.sh` → builds `~/Desktop/LivePhotoMaker.app`.

**File order matters**: models before views, AppState before views, L10n/GlassComponents before views.

---

## Common Gotchas

- **`onChange` compatibility**: target is macOS 13. Use `onChange(of: x) { newVal in }` — NOT `{ _, new in }` (that's macOS 14+)
- **CIFilter thread safety**: never store a `CIFilter` object across threads; serialize params as `[String: Any]` dict and recreate in AVVideoComposition handler
- **Passthrough + grade/slowMo**: both force preset → `HighestQuality`; handled in `resolveAVPreset()` + `exportVideo()`
- **still-image-time is relative**: it's seconds from trimmed clip start, not absolute position in original asset. If slowMo: `(coverTime - startTime) * 2`
- **AppState is `@MainActor`**: methods that touch AVPlayer or trigger UI updates need `Task { @MainActor in }` or `@MainActor func`
- **`AVMutableVideoComposition(asset:applyingCIFiltersWithHandler:)`**: synchronous init (not async)
- **Portrait detection**: `naturalSize.applying(preferredTransform)` → if `|height| > |width|` → portrait layout
- **macOS 15 SDK required**: `dynamicRangePolicy = .matchSource` is macOS 15 API; CI uses `macos-15` runner

---

## Release

Tag to trigger CI build + GitHub Release:
```bash
git tag -a v1.x.0 -m "v1.x.0 — description" && git push origin v1.x.0
```

CI: `.github/workflows/release.yml` — `macos-15` runner, builds DMG, uploads to release.
