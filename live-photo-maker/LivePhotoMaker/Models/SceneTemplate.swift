import Foundation

/// Extensible scene category stored in `templates/categories.json`.
struct SceneCategory: Codable, Identifiable, Equatable, Hashable {
    var id: String
    var nameZh: String
    var nameEn: String
    var iconName: String
    var sortOrder: Int

    @MainActor
    var displayName: String {
        L10n.shared.lang == .zh ? nameZh : nameEn
    }

    static let defaultCategories: [SceneCategory] = [
        SceneCategory(id: "dining", nameZh: "饮食模板", nameEn: "Dining", iconName: "fork.knife", sortOrder: 0),
        SceneCategory(id: "mirror_selfie", nameZh: "对镜自拍", nameEn: "Mirror Selfie", iconName: "person.crop.rectangle", sortOrder: 1)
    ]
}

/// Reusable scene-based image generation template stored under `templates/<categoryId>/<id>/`.
struct SceneTemplate: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var categoryId: String
    var sceneTag: String
    var referenceImages: [String]
    var lockedElements: String
    var variableRules: String
    var containerRule: String
    var preferredMotionTemplate: String
    var aspectRatio: String
    var allowMultiContainer: Bool
    var minContainers: Int
    var maxContainers: Int
    var createdAt: String

    var preferredMotion: ImageMotionTemplate {
        ImageMotionTemplate(rawValue: preferredMotionTemplate) ?? .handheldLive
    }

    /// Builds a consistent prompt for reference-guided image editing so the generated
    /// photo retains the exact background, lighting, and casual iPhone authenticity.
    func buildImagePrompt(requestedSubject: String) -> String {
        let subject = requestedSubject.trimmingCharacters(in: .whitespacesAndNewlines)
        let containerClause: String
        if allowMultiContainer && minContainers < maxContainers {
            containerClause = "\(containerRule) Note: container count is flexible between \(minContainers) and \(maxContainers) depending on what fits the meal naturally (for example, 1 single bowl alone is completely fine when requested)."
        } else {
            containerClause = containerRule
        }

        return """
        Edit the provided reference photo into a realistic, everyday smartphone photo (authentic casual iPhone snapshot, natural ambient indoor daylight, realistic food texture, zero studio polish, zero text overlays, zero watermarks).

        LOCKED ELEMENTS (keep unchanged from the reference image):
        \(lockedElements)

        VARIABLE RULES (what should change):
        \(variableRules)
        \(containerClause)

        TARGET CONTENT FOR THIS PHOTO:
        \(subject.isEmpty ? "Healthy everyday balanced home-style meal matching the scene naturally." : subject)
        """
    }
}
