import Foundation
import AppKit

/// Manages scene categories, templates, reference images, and the recipe pool
/// directly inside the Git repository's `templates/` directory for cross-Mac sync.
@MainActor
final class SceneTemplateStore: ObservableObject {
    @Published var categories: [SceneCategory] = []
    @Published var templates: [SceneTemplate] = []
    @Published var recipes: [RecipeIdea] = []
    @Published var templatesRootURL: URL

    private static let customRootKey = "sceneTemplatesRootPath"

    init() {
        self.templatesRootURL = Self.resolveInitialRootURL()
        reloadAll()
    }

    // MARK: - Root directory discovery

    static func resolveInitialRootURL() -> URL {
        let fm = FileManager.default
        if let saved = UserDefaults.standard.string(forKey: customRootKey), !saved.isEmpty {
            let url = URL(fileURLWithPath: saved)
            if fm.fileExists(atPath: url.path) {
                return url
            }
        }

        // Probe upwards from app bundle and current working directory to locate repo `templates/`
        let seeds: [URL] = [
            Bundle.main.bundleURL,
            URL(fileURLWithPath: fm.currentDirectoryPath)
        ]
        for seed in seeds {
            var dir = seed
            for _ in 0..<8 {
                let candidate = dir.appendingPathComponent("templates")
                let catFile = candidate.appendingPathComponent("categories.json")
                if fm.fileExists(atPath: catFile.path) {
                    return candidate
                }
                let parent = dir.deletingLastPathComponent()
                if parent.path == dir.path { break }
                dir = parent
            }
        }

        // Fallback to Application Support if running outside repo without linking folder
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        return appSupport.appendingPathComponent("LivePhotoMaker/templates")
    }

    func setTemplatesRoot(_ url: URL) {
        templatesRootURL = url
        UserDefaults.standard.set(url.path, forKey: Self.customRootKey)
        reloadAll()
    }

    func pickTemplatesRootFolder() {
        let panel = NSOpenPanel()
        panel.title = L10n.shared.t("选择仓库 templates 目录", "Select Repository templates Folder")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = templatesRootURL.deletingLastPathComponent()
        if panel.runModal() == .OK, let picked = panel.url {
            // If user picked repo root containing `templates/`, descend into it
            let inner = picked.appendingPathComponent("templates")
            if picked.lastPathComponent != "templates",
               FileManager.default.fileExists(atPath: inner.appendingPathComponent("categories.json").path) {
                setTemplatesRoot(inner)
            } else {
                setTemplatesRoot(picked)
            }
        }
    }

    // MARK: - Load & Reload

    func reloadAll() {
        let fm = FileManager.default
        try? fm.createDirectory(at: templatesRootURL, withIntermediateDirectories: true)

        // 1. Categories
        let catURL = templatesRootURL.appendingPathComponent("categories.json")
        if let data = try? Data(contentsOf: catURL),
           let decoded = try? JSONDecoder().decode([SceneCategory].self, from: data),
           !decoded.isEmpty {
            categories = decoded.sorted { $0.sortOrder < $1.sortOrder }
        } else {
            categories = SceneCategory.defaultCategories
            try? persistCategories()
        }

        // 2. Recipes pool
        let recipesURL = templatesRootURL.appendingPathComponent("recipes_pool.json")
        if let data = try? Data(contentsOf: recipesURL),
           let decoded = try? JSONDecoder().decode([RecipeIdea].self, from: data) {
            recipes = decoded
        } else {
            recipes = []
        }

        // 3. Templates across all category subdirectories
        var loadedTemplates: [SceneTemplate] = []
        let decoder = JSONDecoder()
        for category in categories {
            let catDir = templatesRootURL.appendingPathComponent(category.id)
            guard let subdirs = try? fm.contentsOfDirectory(
                at: catDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for subdir in subdirs {
                let tplFile = subdir.appendingPathComponent("template.json")
                guard let data = try? Data(contentsOf: tplFile),
                      let tpl = try? decoder.decode(SceneTemplate.self, from: data) else { continue }
                loadedTemplates.append(tpl)
            }
        }
        templates = loadedTemplates.sorted { $0.createdAt < $1.createdAt || ($0.createdAt == $1.createdAt && $0.name < $1.name) }
    }

    // MARK: - Queries

    func templates(in categoryId: String) -> [SceneTemplate] {
        templates.filter { $0.categoryId == categoryId }
    }

    func templateDirectory(for template: SceneTemplate) -> URL {
        templatesRootURL
            .appendingPathComponent(template.categoryId)
            .appendingPathComponent(template.id)
    }

    func referenceImageURLs(for template: SceneTemplate) -> [URL] {
        let dir = templateDirectory(for: template)
        return template.referenceImages
            .map { dir.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func primaryReferenceImageURL(for template: SceneTemplate) -> URL? {
        referenceImageURLs(for: template).first
    }

    // MARK: - Mutations (Categories, Templates, Recipes)

    func addCategory(name: String, iconName: String = "folder") throws -> SceneCategory {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let slugBase = trimmed.lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let id = (slugBase.isEmpty ? "cat_\(Int(Date().timeIntervalSince1970))" : slugBase)
        let uniqueId = categories.contains(where: { $0.id == id })
            ? "\(id)_\(Int(Date().timeIntervalSince1970) % 10000)"
            : id
        let cat = SceneCategory(
            id: uniqueId,
            nameZh: trimmed,
            nameEn: trimmed,
            iconName: iconName,
            sortOrder: (categories.map(\.sortOrder).max() ?? 0) + 1
        )
        categories.append(cat)
        let dir = templatesRootURL.appendingPathComponent(cat.id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try persistCategories()
        return cat
    }

    func saveNewTemplate(_ template: SceneTemplate, sourceImageURLs: [URL]) throws -> SceneTemplate {
        let fm = FileManager.default
        let dir = templatesRootURL
            .appendingPathComponent(template.categoryId)
            .appendingPathComponent(template.id)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var storedNames: [String] = []
        for (idx, srcURL) in sourceImageURLs.enumerated() {
            let ext = srcURL.pathExtension.isEmpty ? "jpg" : srcURL.pathExtension.lowercased()
            let fileName = idx == 0 ? "reference.\(ext)" : "reference_\(idx + 1).\(ext)"
            let destURL = dir.appendingPathComponent(fileName)
            try? fm.removeItem(at: destURL)
            try fm.copyItem(at: srcURL, to: destURL)
            storedNames.append(fileName)
        }

        var updated = template
        if !storedNames.isEmpty {
            updated.referenceImages = storedNames
        }
        try writeTemplateJSON(updated, in: dir)
        if let existingIdx = templates.firstIndex(where: { $0.id == updated.id && $0.categoryId == updated.categoryId }) {
            templates[existingIdx] = updated
        } else {
            templates.append(updated)
        }
        return updated
    }

    func updateTemplate(_ template: SceneTemplate, previousCategoryId: String? = nil) throws {
        let fm = FileManager.default
        if let prevCat = previousCategoryId, prevCat != template.categoryId {
            let oldDir = templatesRootURL.appendingPathComponent(prevCat).appendingPathComponent(template.id)
            let newDir = templateDirectory(for: template)
            try fm.createDirectory(at: newDir.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: oldDir.path) {
                try? fm.removeItem(at: newDir)
                try fm.moveItem(at: oldDir, to: newDir)
            }
        }
        let dir = templateDirectory(for: template)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try writeTemplateJSON(template, in: dir)
        if let idx = templates.firstIndex(where: { $0.id == template.id }) {
            templates[idx] = template
        }
    }

    func deleteTemplate(_ template: SceneTemplate) throws {
        let dir = templateDirectory(for: template)
        try? FileManager.default.removeItem(at: dir)
        templates.removeAll { $0.id == template.id && $0.categoryId == template.categoryId }
    }

    func addRecipe(_ recipe: RecipeIdea) throws {
        recipes.insert(recipe, at: 0)
        try persistRecipes()
    }

    func deleteRecipe(_ recipe: RecipeIdea) throws {
        recipes.removeAll { $0.id == recipe.id }
        try persistRecipes()
    }

    // MARK: - Persistence helpers

    private func persistCategories() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(categories)
        try data.write(to: templatesRootURL.appendingPathComponent("categories.json"))
    }

    private func persistRecipes() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(recipes)
        try data.write(to: templatesRootURL.appendingPathComponent("recipes_pool.json"))
    }

    private func writeTemplateJSON(_ template: SceneTemplate, in directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(template)
        try data.write(to: directory.appendingPathComponent("template.json"))
    }
}
