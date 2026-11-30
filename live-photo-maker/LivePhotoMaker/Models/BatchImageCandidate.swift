import Foundation

enum CandidateSource: Equatable {
    case aiGenerated(templateId: String, templateName: String, recipeTitle: String, promptText: String)
    case userProvided

    var isAI: Bool {
        if case .aiGenerated = self { return true }
        return false
    }

    var badgeText: String {
        isAI ? "AI" : "实拍"
    }
}

enum CandidateRenderState: Equatable {
    case ready
    case generatingImage
    case renderingLive
    case completed
    case failed(String)
}

enum MotionAssignmentStrategy: String, CaseIterable, Identifiable {
    case smart = "smart"
    case handheld = "handheld"
    case focusPull = "focus_pull"
    case steaming = "steaming"
    case slowZoomIn = "zoom_in"
    case warmSunlight = "sunlight"
    case dollyHold = "dolly_hold"

    var id: String { rawValue }

    var fixedTemplate: ImageMotionTemplate? {
        ImageMotionTemplate(rawValue: rawValue)
    }

    @MainActor
    var displayName: String {
        if self == .smart {
            return L10n.shared.t("智能分配动效", "Smart Match")
        }
        return fixedTemplate?.displayName ?? rawValue
    }
}

/// Unified candidate entry in the "AI + Local Photos -> Live Photo" pipeline.
struct BatchImageCandidate: Identifiable, Equatable {
    let id: UUID
    var imageURL: URL
    var source: CandidateSource
    var motionTemplate: ImageMotionTemplate
    var state: CandidateRenderState
    var exportedHEIC: URL?
    var exportedMOV: URL?
    var previewVideoURL: URL?

    init(
        id: UUID = UUID(),
        imageURL: URL,
        source: CandidateSource,
        motionTemplate: ImageMotionTemplate,
        state: CandidateRenderState = .ready
    ) {
        self.id = id
        self.imageURL = imageURL
        self.source = source
        self.motionTemplate = motionTemplate
        self.state = state
    }

    var displayTitle: String {
        switch source {
        case .aiGenerated(_, let templateName, let recipeTitle, _):
            return recipeTitle.isEmpty ? templateName : recipeTitle
        case .userProvided:
            return imageURL.deletingPathExtension().lastPathComponent
        }
    }
}
