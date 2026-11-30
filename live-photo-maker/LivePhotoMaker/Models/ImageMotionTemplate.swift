import Foundation

/// Scene categories for static-photo-to-Live-Photo templates.
enum TemplateCategory: String, CaseIterable, Identifiable, Codable {
    case food         = "food"
    case mirrorSelfie = "mirror_selfie"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .food:         return "fork.knife"
        case .mirrorSelfie: return "person.crop.rectangle"
        }
    }

    @MainActor
    var displayName: String {
        let l10n = L10n.shared
        switch self {
        case .food:         return l10n.categoryFood
        case .mirrorSelfie: return l10n.categoryMirrorSelfie
        }
    }
}

/// Motion templates for converting a single static image into an Apple Live Photo.
/// All templates run 100% locally via CoreImage + AVFoundation; when a Gemini API Key
/// is configured and AI mode is enabled, templates can also drive Gemini Omni 1.2 Flash.
enum ImageMotionTemplate: String, CaseIterable, Identifiable, Codable {
    case handheldLive = "handheld"
    case focusPull    = "focus_pull"
    case steaming     = "steaming"
    case slowZoomIn   = "zoom_in"
    case warmSunlight = "sunlight"
    case dollyHold    = "dolly_hold"

    var id: String { rawValue }

    var category: TemplateCategory {
        switch self {
        case .handheldLive, .focusPull, .steaming, .slowZoomIn, .warmSunlight, .dollyHold:
            return .food
        }
    }

    static func templates(for category: TemplateCategory) -> [ImageMotionTemplate] {
        allCases.filter { $0.category == category }
    }

    var indexNumber: Int {
        switch self {
        case .handheldLive: return 1
        case .focusPull:    return 2
        case .steaming:     return 3
        case .slowZoomIn:   return 4
        case .warmSunlight: return 5
        case .dollyHold:    return 6
        }
    }

    var slug: String {
        String(format: "%02d_%@", indexNumber, rawValue)
    }

    var iconName: String {
        switch self {
        case .handheldLive: return "hand.raised"
        case .focusPull:    return "camera.metering.center.weighted"
        case .steaming:     return "humidity.fill"
        case .slowZoomIn:   return "plus.magnifyingglass"
        case .warmSunlight: return "sun.max"
        case .dollyHold:    return "scope"
        }
    }

    var isAIRecommended: Bool {
        self == .steaming || self == .warmSunlight
    }

    /// Optimal still-image-time fraction (0...1) within the generated clip so the
    /// cover photo and iOS "Make Key Photo" align with the sharpest moment.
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

    @MainActor
    var displayName: String {
        let l10n = L10n.shared
        switch self {
        case .handheldLive: return l10n.tplHandheldName
        case .focusPull:    return l10n.tplFocusPullName
        case .steaming:     return l10n.tplSteamingName
        case .slowZoomIn:   return l10n.tplSlowZoomName
        case .warmSunlight: return l10n.tplSunlightName
        case .dollyHold:    return l10n.tplDollyHoldName
        }
    }

    @MainActor
    var shortDescription: String {
        let l10n = L10n.shared
        switch self {
        case .handheldLive: return l10n.tplHandheldDesc
        case .focusPull:    return l10n.tplFocusPullDesc
        case .steaming:     return l10n.tplSteamingDesc
        case .slowZoomIn:   return l10n.tplSlowZoomDesc
        case .warmSunlight: return l10n.tplSunlightDesc
        case .dollyHold:    return l10n.tplDollyHoldDesc
        }
    }

    /// Prompt sent to Gemini Omni 1.2 Flash when AI image-to-video mode is enabled.
    var aiMotionPrompt: String {
        let baseConstraint = "Use this image as the exact starting frame. Preserve the identical food, tableware, lighting, colors, and framing with zero scene cuts or morphing. Keep it looking like an authentic iPhone Live Photo."
        switch self {
        case .handheldLive:
            return "\(baseConstraint) Add only very subtle, almost imperceptible natural handheld smartphone breathing micro-movement."
        case .focusPull:
            return "\(baseConstraint) Start slightly soft out of focus for the first half second, then smoothly rack focus until the dish is tack-sharp and steady."
        case .steaming:
            return "\(baseConstraint) Add delicate realistic wisps of warm steam rising gently from the hot food/drink and subtle liquid shimmer, keeping the camera nearly still."
        case .slowZoomIn:
            return "\(baseConstraint) Perform a very subtle, natural handheld lean-in toward the center dish with gentle autofocus lock at the end."
        case .warmSunlight:
            return "\(baseConstraint) Add soft natural window sunlight gently flickering and shifting highlights across the food, broth, and table."
        case .dollyHold:
            return "\(baseConstraint) Slowly lean in slightly with subtle natural handheld motion during the first half, then settle smoothly into a crisp still hold at the end."
        }
    }
}
