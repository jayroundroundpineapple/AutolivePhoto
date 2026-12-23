import Foundation
import AVFoundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum WallpaperPackError: LocalizedError {
    case usage(String)
    case invalidInput(String)
    case renderFailed(String)
    case verifyFailed(String)

    var errorDescription: String? {
        switch self {
        case .usage(let message), .invalidInput(let message), .renderFailed(let message), .verifyFailed(let message):
            return message
        }
    }
}

struct WallpaperPackOptions {
    static let allFormats: Set<String> = ["ios", "android", "static"]

    var input: String = ""
    var sku: String?
    var title: String?
    var motion: ImageMotionTemplate = .handheldLive
    var duration: Double = 3.0
    var width: Int = 1080
    var height: Int = 2340
    var fps: Int = 30
    var bitrate: Int = 8_000_000
    var trim: String = "middle"
    var coverFraction: Double?
    var anchorX: Double = 0.5
    var anchorY: Double = 0.5
    var autoEnhance: Bool = false
    /// Also emit `airdrop/<sku>.pvt` (JPG + MOV + metadata.plist) for AirDrop / Files → Photos.
    var pvt: Bool = false
    var outputDir: String = FileManager.default.currentDirectoryPath + "/output/wallpaper_packs"
    var formats: Set<String> = WallpaperPackOptions.allFormats
}

enum WallpaperPackInputKind: String {
    case image
    case video
}

/// Builds a sellable wallpaper SKU pack from one image or one video:
/// iOS Live Photo pair (jpg + mov with shared UUID and `mebx` track), Android/HarmonyOS
/// looping MP4 (H.264, muted, faststart), static wallpapers (phone / home / tablet),
/// preview assets, manifest.json and a buyer-facing setup guide.
@main
struct WallpaperPackCLI {

    static let phoneStaticSize = CGSize(width: 1179, height: 2556)
    static let tabletStaticSize = CGSize(width: 1668, height: 2388)

    static let usageText = """
    wallpaper_pack — build a sellable wallpaper SKU pack from one image or one video.

    USAGE
      run_wallpaper_pack.sh --input <image|video> [--sku <id>] [options]

    REQUIRED
      --input, -i <path>        Source image (jpg/jpeg/png/heic/heif/webp/tif/tiff/bmp) or video (mov/mp4/m4v)

    PACK IDENTITY
      --sku <id>                SKU / 编号, e.g. 000252 (default: input file name)
      --title <text>            Human readable title stored in manifest.json / 使用说明

    MOTION & VIDEO
      --motion <id>             Image input only: handheld | focus_pull | steaming | zoom_in | sunlight | dolly_hold
                                (default: handheld)
      --duration <sec>          Clip length, clamped to 1.0...3.0 (default: 3.0)
      --size <WxH>              Portrait output size, even dims (default: 1080x2340 = 9:19.5)
      --fps <24|30>             Output frame rate (default: 30)
      --bitrate <bps>           H.264 average bitrate (default: 8000000)
      --trim <start|middle|end> Video input only: which part of a longer clip to keep (default: middle)
      --cover <0...1>           Key-photo position as fraction of clip duration
                                (default: template cover point for images, 0.30 for videos)
      --anchor-x <0...1>        Horizontal crop anchor for the image source (default: 0.5)
      --anchor-y <0...1>        Vertical crop anchor for the image source, 0 = top, 1 = bottom (default: 0.5)
      --auto-enhance            Image input only: apply CoreImage auto enhancement before rendering

    OUTPUT
      --output-dir, -o <dir>    Pack root directory (default: ./output/wallpaper_packs)
      --formats <list>          all (default) or comma list of: ios,android,static
      --pvt                     Also write airdrop/<sku>.pvt (Live Photo bundle for AirDrop /
                                iOS Files → Photos); implies the iOS pair
      --help, -h                Show this help

    PACK LAYOUT (<output-dir>/<sku>/)
      manifest.json                 SKU metadata + verification checks
      使用说明.txt                   Buyer-facing setup guide (iOS + Android)
      ios/<sku>.jpg + .mov          Apple Live Photo pair (same UUID + mebx track)
      airdrop/<sku>.pvt             Optional --pvt Live Photo bundle for iPhone import / AirDrop
      android/<sku>.mp4             H.264 MP4 (muted, faststart) for Android / HarmonyOS video wallpapers
      static/lockscreen_*.jpg       Static lock-screen wallpaper
      static/homescreen_*.jpg       Blurred home-screen wallpaper (icon friendly)
      static/tablet_*.jpg           Static tablet wallpaper
      preview/preview.mp4           Preview clip (copy of the Android MP4)
      preview/cover.jpg             Cover still (copy of the lock-screen image)
    """

    // MARK: - Entry point

    static func main() async {
        do {
            let payload = try await run()
            let data = try JSONSerialization.data(
                withJSONObject: payload,
                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            )
            if let text = String(data: data, encoding: .utf8) {
                print(text)
            }
        } catch {
            fputs("error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    // MARK: - Argument parsing

    static func parseArgs(_ arguments: [String]) throws -> WallpaperPackOptions {
        var opts = WallpaperPackOptions()
        var index = 0

        func takeValue(_ flag: String) throws -> String {
            index += 1
            guard index < arguments.count else { throw WallpaperPackError.usage("Missing value for \(flag)") }
            return arguments[index]
        }

        while index < arguments.count {
            let flag = arguments[index]
            switch flag {
            case "--help", "-h":
                print(usageText)
                exit(0)
            case "--input", "-i":
                opts.input = try takeValue(flag)
            case "--sku":
                opts.sku = try takeValue(flag)
            case "--title":
                opts.title = try takeValue(flag)
            case "--motion":
                let raw = try takeValue(flag).lowercased()
                guard let template = ImageMotionTemplate(rawValue: raw) else {
                    let supported = ImageMotionTemplate.allCases.map { $0.rawValue }.joined(separator: " | ")
                    throw WallpaperPackError.usage("Unknown --motion '\(raw)'. Supported: \(supported)")
                }
                opts.motion = template
            case "--duration":
                let raw = try takeValue(flag)
                guard let value = Double(raw), value.isFinite else {
                    throw WallpaperPackError.usage("Invalid --duration '\(raw)'")
                }
                opts.duration = min(max(value, 1.0), 3.0)
            case "--size":
                let raw = try takeValue(flag).lowercased().replacingOccurrences(of: "×", with: "x")
                let parts = raw.split(separator: "x")
                guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w >= 64, h >= 64 else {
                    throw WallpaperPackError.usage("Invalid --size '\(raw)'. Expected WIDTHxHEIGHT, e.g. 1080x2340")
                }
                opts.width = w - (w % 2)
                opts.height = h - (h % 2)
            case "--fps":
                let raw = try takeValue(flag)
                guard let value = Int(raw), value == 24 || value == 30 else {
                    throw WallpaperPackError.usage("--fps must be 24 or 30")
                }
                opts.fps = value
            case "--bitrate":
                let raw = try takeValue(flag)
                guard let value = Int(raw), value >= 500_000, value <= 60_000_000 else {
                    throw WallpaperPackError.usage("--bitrate must be between 500000 and 60000000 bps")
                }
                opts.bitrate = value
            case "--trim":
                let raw = try takeValue(flag).lowercased()
                guard ["start", "middle", "end"].contains(raw) else {
                    throw WallpaperPackError.usage("--trim must be start, middle or end")
                }
                opts.trim = raw
            case "--cover":
                let raw = try takeValue(flag)
                guard let value = Double(raw), value.isFinite else {
                    throw WallpaperPackError.usage("Invalid --cover '\(raw)'")
                }
                opts.coverFraction = clamp01(value)
            case "--anchor-x":
                let raw = try takeValue(flag)
                guard let value = Double(raw), value.isFinite else {
                    throw WallpaperPackError.usage("Invalid --anchor-x '\(raw)'")
                }
                opts.anchorX = clamp01(value)
            case "--anchor-y":
                let raw = try takeValue(flag)
                guard let value = Double(raw), value.isFinite else {
                    throw WallpaperPackError.usage("Invalid --anchor-y '\(raw)'")
                }
                opts.anchorY = clamp01(value)
            case "--auto-enhance":
                opts.autoEnhance = true
            case "--pvt":
                opts.pvt = true
            case "--output-dir", "-o":
                opts.outputDir = try takeValue(flag)
            case "--formats":
                let raw = try takeValue(flag).lowercased()
                if raw == "all" {
                    opts.formats = WallpaperPackOptions.allFormats
                } else {
                    let tokens = raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                    guard !tokens.isEmpty, tokens.allSatisfy({ WallpaperPackOptions.allFormats.contains($0) }) else {
                        throw WallpaperPackError.usage("--formats accepts 'all' or a comma list of ios,android,static")
                    }
                    opts.formats = Set(tokens)
                }
            default:
                throw WallpaperPackError.usage("Unknown argument: \(flag). Run with --help for usage.")
            }
            index += 1
        }

        guard !opts.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw WallpaperPackError.usage("--input is required. Run with --help for usage.")
        }
        return opts
    }

    // MARK: - Pipeline

    static func run() async throws -> [String: Any] {
        let opts = try parseArgs(Array(CommandLine.arguments.dropFirst()))
        let fm = FileManager.default

        let inputURL = URL(fileURLWithPath: (opts.input as NSString).expandingTildeInPath).standardizedFileURL
        guard fm.fileExists(atPath: inputURL.path) else {
            throw WallpaperPackError.invalidInput("Input not found: \(inputURL.path)")
        }
        let kind = try inputKind(for: inputURL)
        let targetSize = CGSize(width: opts.width, height: opts.height)
        let duration = min(max(opts.duration, 1.0), 3.0)
        let fps = opts.fps
        let settings = ExportSettings(
            codec: .h264,
            resolution: .p2160,
            quality: .high,
            frameRate: fps == 24 ? .fps24 : .fps30,
            exportHDR: false,
            muteAudio: true
        )

        let sku = sanitizeSKU(opts.sku ?? inputURL.deletingPathExtension().lastPathComponent)
        let outRoot = URL(fileURLWithPath: (opts.outputDir as NSString).expandingTildeInPath).standardizedFileURL
        let packDir = outRoot.appendingPathComponent(sku, isDirectory: true)
        if fm.fileExists(atPath: packDir.path) {
            try fm.removeItem(at: packDir)
        }
        try fm.createDirectory(at: packDir, withIntermediateDirectories: true)

        let workDir = fm.temporaryDirectory.appendingPathComponent("wallpaper_pack_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        let hasIOS = opts.formats.contains("ios") || opts.pvt
        let hasAndroid = opts.formats.contains("android")
        let hasStatic = opts.formats.contains("static")

        var motionName = "source_video"
        var autoParams: [(name: String, params: [String: Any])] = []
        var tempMovURL: URL
        var coverCG: CGImage
        var staticSourceCI: CIImage
        var coverOffset: Double
        var actualDuration: Double
        var trimStart: Double?
        var coverFractionUsed: Double

        switch kind {
        case .image:
            let template = opts.motion
            motionName = template.rawValue
            let baseURL = workDir.appendingPathComponent("base_crop.jpg")
            try writeCroppedBaseJPEG(
                sourceURL: inputURL,
                targetSize: targetSize,
                anchorX: opts.anchorX,
                anchorY: opts.anchorY,
                to: baseURL
            )
            if opts.autoEnhance {
                let rawCover = try ImageLiveRenderer.renderCoverCGImage(
                    sourceURL: baseURL,
                    template: template,
                    duration: duration,
                    settings: settings,
                    colorGrade: .identity,
                    autoFilterParams: []
                )
                autoParams = ColorGrade.computeAutoFilterParams(from: rawCover)
            }
            tempMovURL = try await ImageLiveRenderer.renderLocalVideo(
                sourceURL: baseURL,
                template: template,
                duration: duration,
                settings: settings,
                colorGrade: .identity,
                autoFilterParams: autoParams,
                bitrateOverride: opts.bitrate
            )
            coverFractionUsed = clamp01(opts.coverFraction ?? template.coverFraction)
            coverOffset = duration * coverFractionUsed
            coverCG = try ImageLiveRenderer.renderCoverCGImage(
                sourceURL: baseURL,
                template: template,
                duration: duration,
                settings: settings,
                colorGrade: .identity,
                autoFilterParams: autoParams,
                progressOverride: coverFractionUsed
            )
            staticSourceCI = try ImageLiveRenderer.loadOrientedCIImage(from: inputURL)
            actualDuration = duration
            trimStart = nil

        case .video:
            let asset = AVURLAsset(url: inputURL)
            guard try await asset.loadTracks(withMediaType: .video).first != nil else {
                throw WallpaperPackError.invalidInput("Input video has no video track: \(inputURL.lastPathComponent)")
            }
            let assetDuration = CMTimeGetSeconds(try await asset.load(.duration))
            guard assetDuration.isFinite, assetDuration >= 0.5 else {
                throw WallpaperPackError.invalidInput("Input video is too short (\(assetDuration)s); need at least 0.5s.")
            }
            actualDuration = min(duration, assetDuration)
            let start: Double
            switch opts.trim {
            case "start":
                start = 0
            case "end":
                start = max(0, assetDuration - actualDuration)
            default:
                start = max(0, (assetDuration - actualDuration) / 2)
            }
            trimStart = start
            tempMovURL = try await WallpaperVideoNormalizer.normalize(
                sourceURL: inputURL,
                targetSize: targetSize,
                clipStart: start,
                duration: actualDuration,
                fps: fps,
                bitrate: opts.bitrate
            )
            coverFractionUsed = clamp01(opts.coverFraction ?? 0.30)
            coverOffset = actualDuration * coverFractionUsed
            coverCG = try await extractCoverCGImage(videoURL: tempMovURL, atSeconds: coverOffset)
            staticSourceCI = CIImage(cgImage: coverCG)
        }
        defer { try? fm.removeItem(at: tempMovURL) }

        var files: [String: String] = [:]
        var contentIdentifier: String?
        var checks: [String: Any] = [:]

        func relativePath(_ url: URL) -> String {
            let prefix = packDir.path.hasSuffix("/") ? packDir.path : packDir.path + "/"
            return url.path.hasPrefix(prefix) ? String(url.path.dropFirst(prefix.count)) : url.path
        }

        if hasIOS {
            let iosDir = packDir.appendingPathComponent("ios", isDirectory: true)
            try fm.createDirectory(at: iosDir, withIntermediateDirectories: true)
            let jpgURL = iosDir.appendingPathComponent("\(sku).jpg")
            let movURL = iosDir.appendingPathComponent("\(sku).mov")
            let creator = LivePhotoCreator()
            let cid = try await creator.createLivePhotoPair(
                coverImage: coverCG,
                videoURL: tempMovURL,
                jpegURL: jpgURL,
                movURL: movURL,
                coverOffset: coverOffset
            )
            contentIdentifier = cid
            files["ios_still"] = relativePath(jpgURL)
            files["ios_video"] = relativePath(movURL)

            let stillOK = try verifyJPEGIdentifier(url: jpgURL, expected: cid)
            let movCheck = try await verifyMOV(url: movURL, expectedIdentifier: cid)
            checks["ios_still_identifier_matches"] = stillOK
            checks["ios_video_has_still_image_time_track"] = movCheck.hasMetadataTrack
            checks["ios_video_identifier_matches"] = movCheck.identifierMatches
            checks["ios_video_duration"] = round3(movCheck.duration)
            checks["ios_video_codec"] = movCheck.codec
            guard stillOK, movCheck.hasMetadataTrack, movCheck.identifierMatches else {
                throw WallpaperPackError.verifyFailed("iOS Live Photo pair verification failed for SKU \(sku)")
            }
        }

        if opts.pvt {
            // `ios/` 已经校验通过：同一 UUID + mebx 的 jpg/mov 直接组成 .pvt 包，
            // 供 Finder 隔空投送或 iOS「文件」→「存储到照片」识别为一张实况照片。
            guard let stillRel = files["ios_still"], let videoRel = files["ios_video"] else {
                throw WallpaperPackError.verifyFailed("--pvt requires the iOS pair, but it was not generated")
            }
            let pvtDir = packDir
                .appendingPathComponent("airdrop", isDirectory: true)
                .appendingPathComponent("\(sku).pvt", isDirectory: true)
            if fm.fileExists(atPath: pvtDir.path) { try fm.removeItem(at: pvtDir) }
            try fm.createDirectory(at: pvtDir, withIntermediateDirectories: true)
            try fm.copyItem(
                at: packDir.appendingPathComponent(stillRel),
                to: pvtDir.appendingPathComponent("\(sku).jpg")
            )
            try fm.copyItem(
                at: packDir.appendingPathComponent(videoRel),
                to: pvtDir.appendingPathComponent("\(sku).mov")
            )
            let pvtPlist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
            \t<key>PFVideoComplementMetadataVersionKey</key>
            \t<string>1</string>
            </dict>
            </plist>
            """
            try pvtPlist.write(
                to: pvtDir.appendingPathComponent("metadata.plist"),
                atomically: true,
                encoding: .utf8
            )
            files["ios_pvt"] = relativePath(pvtDir)
            checks["ios_pvt_ready"] = true
        }

        if hasAndroid {
            let androidDir = packDir.appendingPathComponent("android", isDirectory: true)
            try fm.createDirectory(at: androidDir, withIntermediateDirectories: true)
            let mp4URL = androidDir.appendingPathComponent("\(sku).mp4")
            try await remuxToMP4(videoURL: tempMovURL, outputURL: mp4URL)
            files["android_video"] = relativePath(mp4URL)

            let check = try await verifyMP4(url: mp4URL)
            checks["android_has_video"] = check.hasVideo
            checks["android_has_audio"] = check.hasAudio
            checks["android_size"] = check.sizeString
            checks["android_codec"] = check.codec
            checks["android_duration"] = round3(check.duration)
            checks["android_fps"] = round3(check.fps)
            guard check.hasVideo, !check.hasAudio, check.width == opts.width, check.height == opts.height else {
                throw WallpaperPackError.verifyFailed(
                    "Android MP4 verification failed for SKU \(sku): \(check.sizeString), audio=\(check.hasAudio)"
                )
            }
            guard abs(check.duration - actualDuration) <= 0.3 else {
                throw WallpaperPackError.verifyFailed(
                    "Android MP4 duration \(round3(check.duration))s deviates from expected \(round3(actualDuration))s"
                )
            }

            let previewDir = packDir.appendingPathComponent("preview", isDirectory: true)
            try fm.createDirectory(at: previewDir, withIntermediateDirectories: true)
            let previewURL = previewDir.appendingPathComponent("preview.mp4")
            try fm.copyItem(at: mp4URL, to: previewURL)
            files["preview_video"] = relativePath(previewURL)
        }

        if hasStatic {
            let staticDir = packDir.appendingPathComponent("static", isDirectory: true)
            try fm.createDirectory(at: staticDir, withIntermediateDirectories: true)

            let phoneTag = "\(Int(phoneStaticSize.width))x\(Int(phoneStaticSize.height))"
            let lockscreenURL = staticDir.appendingPathComponent("lockscreen_\(phoneTag).jpg")
            try writeStaticJPEG(source: staticSourceCI, targetSize: phoneStaticSize, style: .plain, autoParams: autoParams, to: lockscreenURL)
            files["static_lockscreen"] = relativePath(lockscreenURL)

            let homescreenURL = staticDir.appendingPathComponent("homescreen_\(phoneTag).jpg")
            try writeStaticJPEG(source: staticSourceCI, targetSize: phoneStaticSize, style: .home, autoParams: autoParams, to: homescreenURL)
            files["static_homescreen"] = relativePath(homescreenURL)

            let tabletTag = "\(Int(tabletStaticSize.width))x\(Int(tabletStaticSize.height))"
            let tabletURL = staticDir.appendingPathComponent("tablet_\(tabletTag).jpg")
            try writeStaticJPEG(source: staticSourceCI, targetSize: tabletStaticSize, style: .plain, autoParams: autoParams, to: tabletURL)
            files["static_tablet"] = relativePath(tabletURL)

            let previewDir = packDir.appendingPathComponent("preview", isDirectory: true)
            try fm.createDirectory(at: previewDir, withIntermediateDirectories: true)
            let coverURL = previewDir.appendingPathComponent("cover.jpg")
            try fm.copyItem(at: lockscreenURL, to: coverURL)
            files["preview_cover"] = relativePath(coverURL)
        }

        files["manifest"] = "manifest.json"
        files["guide"] = "使用说明.txt"

        var sourceInfo: [String: Any] = [
            "input": inputURL.path,
            "kind": kind.rawValue,
            "motion": motionName,
            "motion_applied": kind == .image,
            "auto_enhance": kind == .image && opts.autoEnhance,
            "cover_fraction": round3(coverFractionUsed),
        ]
        if let start = trimStart {
            sourceInfo["trim"] = opts.trim
            sourceInfo["clip_start"] = round3(start)
        }

        var videoInfo: [String: Any] = [
            "width": opts.width,
            "height": opts.height,
            "fps": fps,
            "duration": round3(actualDuration),
            "codec": "avc1",
            "bitrate": opts.bitrate,
            "cover_offset": round3(coverOffset),
            "content_identifier": contentIdentifier ?? NSNull(),
        ]
        if let codec = checks["ios_video_codec"] as? String, codec != "unknown" {
            videoInfo["codec"] = codec
        }

        var manifest: [String: Any] = [
            "schema": "autolive.wallpaper_pack/1",
            "sku": sku,
            "title": opts.title ?? sku,
            "created_at": iso8601Now(),
            "source": sourceInfo,
            "video": videoInfo,
            "static_sizes": [
                "lockscreen": "\(Int(phoneStaticSize.width))x\(Int(phoneStaticSize.height))",
                "homescreen": "\(Int(phoneStaticSize.width))x\(Int(phoneStaticSize.height))",
                "tablet": "\(Int(tabletStaticSize.width))x\(Int(tabletStaticSize.height))",
            ],
            "files": files,
            "checks": checks,
        ]
        if !hasStatic {
            manifest.removeValue(forKey: "static_sizes")
        }

        let manifestURL = packDir.appendingPathComponent("manifest.json")
        let manifestData = try JSONSerialization.data(
            withJSONObject: manifest,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try manifestData.write(to: manifestURL, options: .atomic)

        let guideURL = packDir.appendingPathComponent("使用说明.txt")
        let guide = guideText(
            sku: sku,
            title: opts.title,
            duration: actualDuration,
            width: opts.width,
            height: opts.height,
            hasIOS: hasIOS,
            hasAndroid: hasAndroid,
            hasStatic: hasStatic
        )
        try guide.write(to: guideURL, atomically: true, encoding: .utf8)

        return [
            "sku": sku,
            "pack_dir": packDir.path,
            "input": inputURL.path,
            "input_kind": kind.rawValue,
            "motion": motionName,
            "duration": round3(actualDuration),
            "size": "\(opts.width)x\(opts.height)",
            "fps": fps,
            "content_identifier": contentIdentifier ?? NSNull(),
            "files": files,
            "checks": checks,
        ]
    }

    // MARK: - Input helpers

    static func inputKind(for url: URL) throws -> WallpaperPackInputKind {
        let ext = url.pathExtension.lowercased()
        if ["jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "bmp"].contains(ext) {
            return .image
        }
        if ["mov", "mp4", "m4v"].contains(ext) {
            return .video
        }
        throw WallpaperPackError.invalidInput(
            "Unsupported input extension '.\(ext)'. Supported: jpg/jpeg/png/heic/heif/webp/tif/tiff/bmp and mov/mp4/m4v."
        )
    }

    static func sanitizeSKU(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedPunctuation = CharacterSet(charactersIn: "-_.")
        var out = ""
        for scalar in trimmed.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || allowedPunctuation.contains(scalar) {
                out.unicodeScalars.append(scalar)
            } else if scalar == " " {
                out.append("_")
            } else {
                out.append("_")
            }
        }
        let cleaned = out.trimmingCharacters(in: CharacterSet(charactersIn: "_."))
        if cleaned.isEmpty {
            return "sku_\(Int(Date().timeIntervalSince1970))"
        }
        return cleaned
    }

    // MARK: - Image helpers

    static func clamp01(_ value: Double) -> Double {
        min(max(value, 0.0), 1.0)
    }

    static func round3(_ value: Double) -> Double {
        (value * 1000).rounded() / 1000
    }

    static func iso8601Now() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date())
    }

    /// Aspect-fills `image` into `targetSize` and applies crop anchors.
    /// `anchorY`: 0 = keep the top of the image, 1 = keep the bottom (0.5 = center).
    static func aspectFill(_ image: CIImage, targetSize: CGSize, anchorX: Double, anchorY: Double) -> CIImage {
        let extent = image.extent
        let scale = max(targetSize.width / extent.width, targetSize.height / extent.height)
        let scaledWidth = extent.width * scale
        let scaledHeight = extent.height * scale
        let freeX = max(0, scaledWidth - targetSize.width)
        let freeY = max(0, scaledHeight - targetSize.height)
        let tx = freeX * clamp01(anchorX)
        let ty = freeY * (1.0 - clamp01(anchorY))
        let transform = CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: -tx, y: -ty))
        return image.transformed(by: transform).cropped(to: CGRect(origin: .zero, size: targetSize))
    }

    static func writeJPEG(cgImage: CGImage, quality: Double, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw WallpaperPackError.renderFailed("Could not create JPEG destination: \(url.path)")
        }
        let properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw WallpaperPackError.renderFailed("Could not write JPEG: \(url.path)")
        }
    }

    static func writeCroppedBaseJPEG(sourceURL: URL, targetSize: CGSize, anchorX: Double, anchorY: Double, to url: URL) throws {
        let sourceCI = try ImageLiveRenderer.loadOrientedCIImage(from: sourceURL)
        let cropped = aspectFill(sourceCI, targetSize: targetSize, anchorX: anchorX, anchorY: anchorY)
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(cropped, from: CGRect(origin: .zero, size: targetSize)) else {
            throw WallpaperPackError.renderFailed("Could not crop/resize source image to \(Int(targetSize.width))x\(Int(targetSize.height))")
        }
        try writeJPEG(cgImage: cgImage, quality: 1.0, to: url)
    }

    enum StaticStyle {
        case plain
        case home
    }

    static func writeStaticJPEG(
        source: CIImage,
        targetSize: CGSize,
        style: StaticStyle,
        autoParams: [(name: String, params: [String: Any])],
        to url: URL
    ) throws {
        let rect = CGRect(origin: .zero, size: targetSize)
        var image = aspectFill(source, targetSize: targetSize, anchorX: 0.5, anchorY: 0.5)
        if !autoParams.isEmpty {
            image = ColorGrade.identity.apply(to: image, autoParams: autoParams).cropped(to: rect)
        }
        if style == .home {
            if let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(image.clampedToExtent(), forKey: kCIInputImageKey)
                blur.setValue(34.0, forKey: kCIInputRadiusKey)
                if let output = blur.outputImage {
                    image = output.cropped(to: rect)
                }
            }
            if let controls = CIFilter(name: "CIColorControls") {
                controls.setValue(image, forKey: kCIInputImageKey)
                controls.setValue(0.92, forKey: "inputSaturation")
                controls.setValue(-0.12, forKey: "inputBrightness")
                if let output = controls.outputImage {
                    image = output.cropped(to: rect)
                }
            }
        }
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(image, from: rect) else {
            throw WallpaperPackError.renderFailed("Could not render static wallpaper \(Int(targetSize.width))x\(Int(targetSize.height))")
        }
        try writeJPEG(cgImage: cgImage, quality: 0.92, to: url)
    }

    // MARK: - Video helpers

    static func extractCoverCGImage(videoURL: URL, atSeconds seconds: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: videoURL))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        do {
            let (image, _) = try await generator.image(at: time)
            return image
        } catch {
            throw WallpaperPackError.renderFailed("Could not extract cover frame at \(round3(seconds))s: \(error.localizedDescription)")
        }
    }

    /// Re-muxes a video-only MOV into a faststart MP4 (no audio) for Android / HarmonyOS playback.
    static func remuxToMP4(videoURL: URL, outputURL: URL) async throws {
        let asset = AVURLAsset(url: videoURL)
        guard let sourceTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw WallpaperPackError.renderFailed("Rendered video has no video track")
        }
        let duration = try await asset.load(.duration)
        let preferredTransform = try await sourceTrack.load(.preferredTransform)

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw WallpaperPackError.renderFailed("Could not create MP4 composition track")
        }
        try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceTrack, at: .zero)
        track.preferredTransform = preferredTransform

        try? FileManager.default.removeItem(at: outputURL)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            throw WallpaperPackError.renderFailed("Could not create MP4 export session")
        }
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await session.export()
        if let error = session.error {
            throw WallpaperPackError.renderFailed("MP4 remux failed: \(error.localizedDescription)")
        }
        guard session.status == .completed else {
            throw WallpaperPackError.renderFailed("MP4 remux failed with status \(session.status.rawValue)")
        }
    }

    // MARK: - Verification

    static func fourCC(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF),
        ]
        let text = String(bytes: bytes, encoding: .ascii) ?? "????"
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func verifyJPEGIdentifier(url: URL, expected: String) throws -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let makerApple = properties[kCGImagePropertyMakerAppleDictionary] as? [String: Any]
        else {
            return false
        }
        if let identifier = makerApple["17"] as? String {
            return identifier == expected
        }
        return false
    }

    struct MOVVerification {
        var hasMetadataTrack: Bool
        var identifierMatches: Bool
        var duration: Double
        var codec: String
    }

    static func verifyMOV(url: URL, expectedIdentifier: String) async throws -> MOVVerification {
        let asset = AVURLAsset(url: url)
        let duration = CMTimeGetSeconds(try await asset.load(.duration))
        let metadataTracks = try await asset.loadTracks(withMediaType: .metadata)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)

        var codec = "unknown"
        if let videoTrack = videoTracks.first {
            let descriptions = try await videoTrack.load(.formatDescriptions)
            for desc in descriptions {
                let formatDescription = desc as CMFormatDescription
                codec = fourCC(CMFormatDescriptionGetMediaSubType(formatDescription))
                break
            }
        }

        var identifierMatches = false
        let metadataItems = (try? await asset.loadMetadata(for: .quickTimeMetadata)) ?? []
        for item in metadataItems {
            let identifier = item.identifier?.rawValue ?? ""
            if identifier == "com.apple.quicktime.content.identifier" {
                if let value = try? await item.load(.stringValue), value == expectedIdentifier {
                    identifierMatches = true
                    break
                }
            }
        }
        if !identifierMatches, let raw = try? Data(contentsOf: url), raw.range(of: Data(expectedIdentifier.utf8)) != nil {
            identifierMatches = true
        }

        return MOVVerification(
            hasMetadataTrack: !metadataTracks.isEmpty,
            identifierMatches: identifierMatches,
            duration: duration,
            codec: codec
        )
    }

    struct MP4Verification {
        var hasVideo: Bool
        var hasAudio: Bool
        var width: Int
        var height: Int
        var duration: Double
        var fps: Double
        var codec: String
        var sizeString: String { "\(width)x\(height)" }
    }

    static func verifyMP4(url: URL) async throws -> MP4Verification {
        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = CMTimeGetSeconds(try await asset.load(.duration))

        var width = 0
        var height = 0
        var fps = 0.0
        var codec = "unknown"
        if let videoTrack = videoTracks.first {
            let naturalSize = try await videoTrack.load(.naturalSize)
            let transform = try await videoTrack.load(.preferredTransform)
            let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
            width = Int(abs(rect.width).rounded())
            height = Int(abs(rect.height).rounded())
            fps = Double(try await videoTrack.load(.nominalFrameRate))
            let descriptions = try await videoTrack.load(.formatDescriptions)
            for desc in descriptions {
                let formatDescription = desc as CMFormatDescription
                codec = fourCC(CMFormatDescriptionGetMediaSubType(formatDescription))
                break
            }
        }

        return MP4Verification(
            hasVideo: !videoTracks.isEmpty,
            hasAudio: !audioTracks.isEmpty,
            width: width,
            height: height,
            duration: duration,
            fps: fps,
            codec: codec
        )
    }

    // MARK: - Guide

    static func guideText(
        sku: String,
        title: String?,
        duration: Double,
        width: Int,
        height: Int,
        hasIOS: Bool,
        hasAndroid: Bool,
        hasStatic: Bool
    ) -> String {
        let displayTitle = (title?.isEmpty == false ? title! : "动态壁纸")
        var lines: [String] = []
        lines.append("【编号】\(sku)")
        lines.append("【标题】\(displayTitle)")
        lines.append("【规格】动态 \(width)x\(height) · \(String(format: "%.1f", duration))s" + (hasStatic ? " · 静态多尺寸" : ""))
        lines.append("")
        lines.append("【包含内容】")
        if hasIOS {
            lines.append("  ios/\(sku).jpg + ios/\(sku).mov  —— 苹果实况照片配对素材（同一内容标识）")
        }
        if hasAndroid {
            lines.append("  android/\(sku).mp4  —— 安卓 / 鸿蒙动态壁纸视频（H.264，无声循环）")
        }
        if hasStatic {
            lines.append("  static/lockscreen_1179x2556.jpg  —— 手机锁屏静态壁纸")
            lines.append("  static/homescreen_1179x2556.jpg  —— 手机主屏静态壁纸（已虚化，图标更清晰）")
            lines.append("  static/tablet_1668x2388.jpg      —— 平板静态壁纸")
        }
        lines.append("  preview/  —— 预览视频与封面图")
        lines.append("")
        if hasIOS {
            lines.append("【iPhone 设置动态锁屏（iOS 17 及以上，iPhone XS / XR 及以后机型）】")
            lines.append("1. 把 ios/ 下的 .jpg 与 .mov 作为一张实况照片保存到「照片」App：")
            lines.append("   · 使用配套壁纸 App：在 App 内点「保存到相册 / 设为壁纸」即可一键完成；")
            lines.append("   · 手动导入：需要支持实况照片导入的工具，将 jpg + mov 配对导入相册。")
            lines.append("2. 打开「照片」→ 找到这张实况照片（左上角带 LIVE 标志）→ 点左下角「分享」→「用作墙纸」。")
            lines.append("3. 确认左下角「实况」图标为开启状态，双指缩放 / 拖动调整构图，点右上角「添加」。")
            lines.append("4. 选择「设为锁定屏幕」。主屏幕不会动，这是 iOS 系统限制。")
            lines.append("5. 每次点亮锁屏会自动播放一次动效；开启低电量模式或「减弱动态效果」时动效会暂停。")
            lines.append("")
        }
        if hasAndroid {
            lines.append("【Android / HarmonyOS 设置动态壁纸】")
            lines.append("1. 把 android/\(sku).mp4 保存到手机，或直接在配套壁纸 App 内点「一键设为壁纸」。")
            lines.append("2. 用配套 App 设置最省事；也可以进系统「设置 → 壁纸 / 主题」的「视频壁纸 / 动态壁纸」入口选择该视频")
            lines.append("   （不同品牌入口不同，部分机型仅支持主屏幕或需要额外授权，以实际机型为准）。")
            lines.append("3. 若系统不支持视频壁纸，可安装支持本地视频的壁纸 App 导入 mp4 后应用。")
            lines.append("")
        }
        lines.append("【常见问题】")
        lines.append("· iPhone 主屏幕为什么不动？iOS 只支持锁屏实况照片动效，主屏幕始终显示静态画面。")
        lines.append("· 墙纸设置里没有「实况」开关？请确认机型为 iPhone XS / XR 及以上、系统为 iOS 17 及以上，并关闭低电量模式与「减弱动态效果」。")
        lines.append("· 安卓锁屏不动？部分厂商只允许第三方动态壁纸运行在主屏幕，锁屏请使用静态壁纸。")
        lines.append("")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Video normalizer (video input → H.264 MOV at wallpaper size)

enum WallpaperVideoNormalizer {

    /// Crops / scales a source video to `targetSize` (aspect-fill, center crop), trims a
    /// `duration`-second clip starting at `clipStart`, drops audio, caps frame rate to `fps`
    /// and encodes H.264 at `bitrate`. Returns a temporary MOV URL (caller removes it).
    static func normalize(
        sourceURL: URL,
        targetSize: CGSize,
        clipStart: Double,
        duration: Double,
        fps: Int,
        bitrate: Int
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: sourceURL)
            guard let sourceTrack = try await asset.loadTracks(withMediaType: .video).first else {
                throw WallpaperPackError.invalidInput("Input video has no video track")
            }
            let naturalSize = try await sourceTrack.load(.naturalSize)
            let preferredTransform = try await sourceTrack.load(.preferredTransform)
            let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
            let fallbackW = abs(transformedRect.width)
            let fallbackH = abs(transformedRect.height)

            let composition = AVMutableComposition()
            guard let compTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                throw WallpaperPackError.renderFailed("Could not create video composition track")
            }
            let range = CMTimeRange(
                start: CMTime(seconds: max(0, clipStart), preferredTimescale: 600),
                duration: CMTime(seconds: duration, preferredTimescale: 600)
            )
            try compTrack.insertTimeRange(range, of: sourceTrack, at: .zero)
            compTrack.preferredTransform = preferredTransform

            let renderRect = CGRect(origin: .zero, size: targetSize)
            let videoComposition = AVMutableVideoComposition(
                asset: composition,
                applyingCIFiltersWithHandler: { request in
                    let source = request.sourceImage
                    let extent = source.extent
                    let curW = extent.width > 0 ? extent.width : fallbackW
                    let curH = extent.height > 0 ? extent.height : fallbackH
                    let scale = max(targetSize.width / curW, targetSize.height / curH)
                    let scaledW = curW * scale
                    let scaledH = curH * scale
                    let offsetX = (scaledW - targetSize.width) * 0.5
                    let offsetY = (scaledH - targetSize.height) * 0.5
                    let image = source
                        .transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
                        .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                        .transformed(by: CGAffineTransform(translationX: -offsetX, y: -offsetY))
                        .cropped(to: renderRect)
                    request.finish(with: image, context: nil)
                }
            )
            videoComposition.renderSize = targetSize
            videoComposition.frameDuration = CMTime(value: 1, timescale: Int32(fps))

            let reader: AVAssetReader
            do {
                reader = try AVAssetReader(asset: composition)
            } catch {
                throw WallpaperPackError.renderFailed("Could not create asset reader: \(error.localizedDescription)")
            }
            let readerOutput = AVAssetReaderVideoCompositionOutput(
                videoTracks: [compTrack],
                videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            )
            readerOutput.videoComposition = videoComposition
            readerOutput.alwaysCopiesSampleData = false
            guard reader.canAdd(readerOutput) else {
                throw WallpaperPackError.renderFailed("Could not add video composition reader output")
            }
            reader.add(readerOutput)

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("wallpaper_norm_\(UUID().uuidString)")
                .appendingPathExtension("mov")
            try? FileManager.default.removeItem(at: outputURL)

            let writer: AVAssetWriter
            do {
                writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
            } catch {
                throw WallpaperPackError.renderFailed("Could not create asset writer: \(error.localizedDescription)")
            }
            let width = Int(targetSize.width)
            let height = Int(targetSize.height)
            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: bitrate,
                    AVVideoExpectedSourceFrameRateKey: fps,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                ],
            ]
            let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            writerInput.expectsMediaDataInRealTime = false
            let pixelAttributes: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: writerInput,
                sourcePixelBufferAttributes: pixelAttributes
            )
            guard writer.canAdd(writerInput) else {
                throw WallpaperPackError.renderFailed("Could not add video writer input")
            }
            writer.add(writerInput)
            guard writer.startWriting() else {
                throw WallpaperPackError.renderFailed(writer.error?.localizedDescription ?? "Could not start writer")
            }
            writer.startSession(atSourceTime: .zero)
            guard reader.startReading() else {
                throw WallpaperPackError.renderFailed(reader.error?.localizedDescription ?? "Could not start reader")
            }

            let minInterval = 1.0 / Double(fps)
            var lastPTS = -Double.infinity
            var appendedFrames = 0

            while let sample = readerOutput.copyNextSampleBuffer() {
                let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                let ptsSeconds = CMTimeGetSeconds(pts)
                if ptsSeconds.isFinite, ptsSeconds - lastPTS < minInterval - 0.0008 {
                    continue
                }
                guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample) else {
                    continue
                }
                while !writerInput.isReadyForMoreMediaData {
                    if writer.status == .failed || writer.status == .cancelled {
                        throw WallpaperPackError.renderFailed(writer.error?.localizedDescription ?? "Video writer aborted")
                    }
                    try await Task.sleep(nanoseconds: 3_000_000)
                }
                if !adaptor.append(pixelBuffer, withPresentationTime: pts) {
                    throw WallpaperPackError.renderFailed(writer.error?.localizedDescription ?? "Could not append frame")
                }
                lastPTS = ptsSeconds
                appendedFrames += 1
            }

            if reader.status == .failed {
                throw WallpaperPackError.renderFailed(reader.error?.localizedDescription ?? "Video reader failed")
            }
            writerInput.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed, appendedFrames > 0 else {
                throw WallpaperPackError.renderFailed(writer.error?.localizedDescription ?? "Normalized video write failed")
            }
            return outputURL
        }.value
    }
}
