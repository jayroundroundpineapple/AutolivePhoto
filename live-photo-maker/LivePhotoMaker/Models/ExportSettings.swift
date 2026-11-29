import Foundation

enum ExportCodec: String, CaseIterable, Identifiable, Codable {
    case h264 = "H.264"
    case hevc = "H.265 HEVC"

    var id: String { rawValue }

    var note: String {
        self == .h264
            ? L10n.shared.codecH264Note
            : L10n.shared.codecHevcNote
    }
}

enum ExportResolution: String, CaseIterable, Identifiable, Codable {
    case p720 = "720p"
    case p1080 = "1080p"
    case p2160 = "4K"
    case source = "Source"

    var id: String { rawValue }
}

enum ExportQuality: String, CaseIterable, Identifiable, Codable {
    case low = "Low"
    case high = "High"
    case source = "Source"

    var id: String { rawValue }

    func approxMbps(codec: ExportCodec, resolution: ExportResolution) -> String {
        if self == .source { return "original" }

        switch (codec, resolution, self) {
        case (.h264, .p720, .low): return "~2 Mbps"
        case (.h264, .p720, .high): return "~6 Mbps"
        case (.h264, .p1080, .low): return "~5 Mbps"
        case (.h264, .p1080, .high): return "~16 Mbps"
        case (.h264, .p2160, _): return "~25 Mbps"
        case (.hevc, .p720, .low): return "~2 Mbps"
        case (.hevc, .p720, .high): return "~4 Mbps"
        case (.hevc, .p1080, .low): return "~3 Mbps"
        case (.hevc, .p1080, .high): return "~8 Mbps"
        case (.hevc, .p2160, _): return "~15 Mbps"
        default: return ""
        }
    }
}

enum ExportFrameRate: String, CaseIterable, Identifiable, Codable {
    case fps24 = "24"
    case fps30 = "30"
    case fps60 = "60"
    case source = "Source"

    var id: String { rawValue }
}

struct ExportSettings: Codable, Equatable {
    var codec: ExportCodec = .hevc
    var resolution: ExportResolution = .source
    var quality: ExportQuality = .high
    var frameRate: ExportFrameRate = .source
    var exportHDR: Bool = false
    var muteAudio: Bool = false
}

enum PlatformPreset: String, CaseIterable, Identifiable, Codable {
    case custom = "Custom"
    case xiaohongshu = "小红书 XHS"
    case douyin = "抖音"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .custom:      return L10n.shared.presetCustom
        case .xiaohongshu: return "🍠 小红书"
        case .douyin:      return "🎵 抖音"
        }
    }

    var recommended: ExportSettings {
        switch self {
        case .custom:
            return ExportSettings()
        case .xiaohongshu:
            return ExportSettings(codec: .h264, resolution: .p720, quality: .low, frameRate: .source, exportHDR: false)
        case .douyin:
            return ExportSettings(codec: .h264, resolution: .p1080, quality: .low, frameRate: .source, exportHDR: false)
        }
    }

    var note: String? {
        switch self {
        case .xiaohongshu:
            return "推荐值：H.264 · 720p · Low · SDR。可自行调整后保存为 Custom Preset"
        case .douyin:
            return "推荐值：H.264 · 1080p · Low · SDR。⚠️ 抖音图片帖不支持 Live Photo 动效"
        case .custom:
            return nil
        }
    }

    var maxDuration: Double? {
        self == .xiaohongshu ? 2.8 : nil
    }
}
