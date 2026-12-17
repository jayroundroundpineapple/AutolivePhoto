import Foundation

/// 把一张静态照片做成实况照片的 6 款镜头动效（本机 CoreImage 渲染，与 macOS 版同款算法）。
enum ImageMotionTemplate: String, CaseIterable, Identifiable, Codable {
    case handheldLive = "handheld"
    case focusPull    = "focus_pull"
    case steaming     = "steaming"
    case slowZoomIn   = "zoom_in"
    case warmSunlight = "sunlight"
    case dollyHold    = "dolly_hold"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .handheldLive: return "hand.raised.fill"
        case .focusPull:    return "camera.aperture"
        case .steaming:     return "humidity.fill"
        case .slowZoomIn:   return "plus.magnifyingglass"
        case .warmSunlight: return "sun.max.fill"
        case .dollyHold:    return "scope"
        }
    }

    var displayName: String {
        switch self {
        case .handheldLive: return "手持呼吸"
        case .focusPull:    return "拉焦"
        case .steaming:     return "热气"
        case .slowZoomIn:   return "缓慢推近"
        case .warmSunlight: return "暖阳"
        case .dollyHold:    return "推近定格"
        }
    }

    var shortDescription: String {
        switch self {
        case .handheldLive: return "轻微手持晃动，像随手拍的呼吸感"
        case .focusPull:    return "从微虚到清晰，焦点慢慢落到主体"
        case .steaming:     return "主体上方冒出淡淡热气，带一点热浪"
        case .slowZoomIn:   return "像手持一样缓缓靠近，末尾自动对焦"
        case .warmSunlight: return "暖光缓缓扫过，画面跟着变暖"
        case .dollyHold:    return "前半段轻轻推近，后半段稳稳定格"
        }
    }

    /// 封面帧在成片中的位置（0...1），用于实况照片的封面与静态图同步。
    var coverFraction: Double {
        switch self {
        case .handheldLive: return 0.50
        case .focusPull:    return 0.85
        case .steaming:     return 0.50
        case .slowZoomIn:   return 0.80
        case .warmSunlight: return 0.50
        case .dollyHold:    return 0.85
        }
    }
}
