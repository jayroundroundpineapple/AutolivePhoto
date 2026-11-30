import Foundation

/// Curated or user-added meal/content prompt idea stored in `templates/recipes_pool.json`.
struct RecipeIdea: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var promptText: String
    var tags: [String]
    var suggestSteaming: Bool

    /// Samples up to `count` unique ideas, prioritizing items whose tags match `preferredTag`.
    static func randomPicks(from pool: [RecipeIdea], count: Int, preferredTag: String? = nil) -> [RecipeIdea] {
        guard !pool.isEmpty, count > 0 else { return [] }
        let tag = preferredTag?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let primary = tag.isEmpty
            ? pool.shuffled()
            : pool.filter { $0.tags.contains(where: { $0.localizedCaseInsensitiveContains(tag) }) }.shuffled()
        let fallback = pool.filter { item in !primary.contains(where: { $0.id == item.id }) }.shuffled()

        var combined = primary + fallback
        if combined.count >= count {
            return Array(combined.prefix(count))
        }
        // Repeat cyclically only if total pool size < requested count
        while combined.count < count {
            combined.append(pool[combined.count % pool.count])
        }
        return combined
    }
}
