import Foundation
import UIKit

/// 与 `wallpaper-pack` 输出目录中的 `manifest.json` 对齐；只解码 App 需要的字段。
struct WallpaperPack: Identifiable {
    let sku: String
    let title: String
    let stillURL: URL
    let videoURL: URL
    let stillImage: UIImage?
    let duration: Double?
    let width: Int?
    let height: Int?
    let fps: Double?
    /// 用户在本机用自己照片生成的实况壁纸（不来自包内编号壁纸库）。
    var isCustom: Bool = false

    var id: String { sku }
    var displayTitle: String { title.isEmpty ? (isCustom ? "我的实况" : "壁纸 \(sku)") : title }
    var skuLabel: String { isCustom ? "我的实况" : "No.\(sku)" }

    var metaText: String {
        var parts: [String] = []
        if let duration { parts.append("\(Self.format(duration)) 秒") }
        if let width, let height { parts.append("\(width) × \(height)") }
        if let fps { parts.append("\(Self.format(fps)) fps") }
        parts.append("实况照片")
        return parts.joined(separator: " · ")
    }

    private static func format(_ value: Double) -> String {
        let rounded = value.rounded()
        if abs(value - rounded) < 0.01 { return String(Int(rounded)) }
        return String(format: "%.1f", value)
    }
}

extension WallpaperPack: Hashable {
    static func == (lhs: WallpaperPack, rhs: WallpaperPack) -> Bool {
        lhs.sku == rhs.sku
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(sku)
    }
}

enum WallpaperLibrary {
    /// 扫描 App 包内 `Packs/<sku>/manifest.json`，自动发现所有编号包（按 SKU 排序）。
    static func loadBundledPacks() -> [WallpaperPack] {
        guard let root = Bundle.main.url(forResource: "Packs", withExtension: nil),
              let enumerator = FileManager.default.enumerator(
                  at: root,
                  includingPropertiesForKeys: [.isRegularFileKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return []
        }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        var packs: [WallpaperPack] = []
        for case let manifestURL as URL in enumerator where manifestURL.lastPathComponent == "manifest.json" {
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? decoder.decode(Manifest.self, from: data) else {
                continue
            }

            let directory = manifestURL.deletingLastPathComponent()
            let stillURL = directory.appendingPathComponent(manifest.files.iosStill)
            let videoURL = directory.appendingPathComponent(manifest.files.iosVideo)
            let fm = FileManager.default
            guard fm.fileExists(atPath: stillURL.path), fm.fileExists(atPath: videoURL.path) else {
                continue
            }

            packs.append(
                WallpaperPack(
                    sku: manifest.sku,
                    title: manifest.title,
                    stillURL: stillURL,
                    videoURL: videoURL,
                    stillImage: UIImage(contentsOfFile: stillURL.path),
                    duration: manifest.video?.duration,
                    width: manifest.video?.width,
                    height: manifest.video?.height,
                    fps: manifest.video?.fps
                )
            )
        }

        return packs.sorted { $0.sku.localizedStandardCompare($1.sku) == .orderedAscending }
    }
}

private struct Manifest: Decodable {
    struct Files: Decodable {
        let iosStill: String
        let iosVideo: String
    }

    struct Video: Decodable {
        let duration: Double?
        let width: Int?
        let height: Int?
        let fps: Double?
    }

    let sku: String
    let title: String
    let files: Files
    let video: Video?
}
