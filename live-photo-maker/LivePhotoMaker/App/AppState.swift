import SwiftUI
import AVKit
import AVFoundation
import AppKit
import UniformTypeIdentifiers
import Combine

@MainActor
final class AppState: ObservableObject {
    // ── Processor & stores ──────────────────────────────────────────────────────
    @Published var processor = VideoProcessor()
    @Published var presetStore = PresetStore()

    // ── Player state ────────────────────────────────────────────────────────────
    @Published var player: AVPlayer?
    @Published var asset: AVAsset?
    @Published var videoURL: URL?

    // ── Image-to-Live mode state ────────────────────────────────────────────────
    @Published var isImageMode = false
    @Published var selectedTemplateCategory: TemplateCategory = .food
    @Published var selectedTemplate: ImageMotionTemplate = .handheldLive
    @Published var imageDuration: Double = 2.5
    @Published var useGeminiAIForTemplates = false
    @Published var geminiAPIKey: String = "" {
        didSet { UserDefaults.standard.set(geminiAPIKey, forKey: "geminiAPIKey") }
    }
    @Published var showGeminiSettings = false
    @Published var isRenderingPreview = false

    // ── File queue ──────────────────────────────────────────────────────────────
    @Published var fileQueue: [FileQueueItem] = []
    @Published var currentQueueIndex: Int = -1

    // ── Timeline state ──────────────────────────────────────────────────────────
    @Published var coverTime: Double = 0
    @Published var startTime: Double = 0
    @Published var endTime: Double = 0
    @Published var thumbnails: [NSImage] = []

    // ── Export settings ─────────────────────────────────────────────────────────
    @Published var exportSettings = ExportSettings()
    @Published var platformPreset: PlatformPreset = .custom

    // ── Custom preset ───────────────────────────────────────────────────────────
    @Published var activeCustomPreset: SavedPreset? = nil
    @Published var showingSaveField = false
    @Published var newPresetName = ""

    // ── UI state ────────────────────────────────────────────────────────────────
    @Published var isDragOver = false
    @Published var showError = false
    @Published var errorMessage = ""
    @Published var coverFramePreview: NSImage?
    @Published var isLoopPreview = false
    @Published var isPortraitVideo = false

    // ── Color grade ─────────────────────────────────────────────────────────────
    @Published var colorGrade = ColorGrade()
    @Published var autoEnhanceEnabled = false
    @Published var autoFilterParams: [(name: String, params: [String: Any])] = []
    @Published var colorPanelExpanded = false
    @Published var gradedCoverPreview: NSImage?
    @Published var slowMotionEnabled = false

    // ── Internal (non-published) ────────────────────────────────────────────────
    var coverPreviewTask: Task<Void, Never>?
    var gradePreviewTask: Task<Void, Never>?
    var imagePreviewTask: Task<Void, Never>?
    var loopObserver: Any? = nil
    private var localPreviewCache: [String: URL] = [:]
    private var aiRawVideoCache: [String: URL] = [:]
    private var aiNormalizedPreviewCache: [String: URL] = [:]

    private var cancellables = Set<AnyCancellable>()

    init() {
        let savedKey = UserDefaults.standard.string(forKey: "geminiAPIKey") ?? ""
        let envKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"] ?? ""
        geminiAPIKey = savedKey.isEmpty ? envKey : savedKey

        // Forward nested ObservableObject changes so SwiftUI picks them up.
        processor.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)

        presetStore.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
    }

    var effectiveGeminiAPIKey: String {
        let trimmed = geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return (ProcessInfo.processInfo.environment["GEMINI_API_KEY"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasGeminiAPIKey: Bool {
        !effectiveGeminiAPIKey.isEmpty
    }

    func hasCachedAIClip(for template: ImageMotionTemplate) -> Bool {
        guard let url = videoURL else { return false }
        return aiRawVideoCache[aiCacheKey(url: url, template: template)] != nil
    }

    // ── Formatting ──────────────────────────────────────────────────────────────

    func formatTime(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        let frac = Int((seconds.truncatingRemainder(dividingBy: 1)) * 100)
        return String(format: "%d:%02d.%02d", mins, secs, frac)
    }

    // ── Cover preview ───────────────────────────────────────────────────────────

    func updateCoverPreview(at time: Double) {
        guard !isImageMode else { return }
        coverPreviewTask?.cancel()
        coverPreviewTask = Task {
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let asset = asset else { return }
            let cmTime = CMTime(seconds: time, preferredTimescale: 600)
            if let cg = try? await processor.extractCoverFrame(asset: asset, at: cmTime, exportHDR: exportSettings.exportHDR) {
                coverFramePreview = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            }
        }
    }

    // ── Color grade helpers ─────────────────────────────────────────────────────

    func scheduleGradePreview() {
        updatePlayerComposition()
        gradePreviewTask?.cancel()
        gradePreviewTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await updateGradedCoverPreview()
        }
    }

    private func updateGradedCoverPreview() async {
        let active = !colorGrade.isIdentity || !autoFilterParams.isEmpty
        guard active else { gradedCoverPreview = nil; return }

        if isImageMode, let url = videoURL {
            let tpl = selectedTemplate
            let dur = imageDuration
            let settings = previewSettingsForImage()
            let grade = colorGrade; let afp = autoFilterParams
            let graded = await Task.detached(priority: .userInitiated) {
                try? ImageLiveRenderer.renderCoverCGImage(
                    sourceURL: url, template: tpl, duration: dur,
                    settings: settings, colorGrade: grade, autoFilterParams: afp)
            }.value
            if let graded {
                gradedCoverPreview = NSImage(cgImage: graded,
                                             size: NSSize(width: graded.width, height: graded.height))
            }
            return
        }

        guard let url = videoURL else { gradedCoverPreview = nil; return }
        let t = CMTime(seconds: coverTime, preferredTimescale: 600)
        let gen = AVAssetImageGenerator(asset: AVAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter  = .zero
        guard let (raw, _) = try? await gen.image(at: t) else { return }
        let grade = colorGrade; let afp = autoFilterParams
        let graded = await Task.detached(priority: .userInitiated) {
            grade.apply(to: raw, autoParams: afp)
        }.value
        gradedCoverPreview = NSImage(cgImage: graded,
                                     size: NSSize(width: graded.width, height: graded.height))
    }

    func runAutoEnhance() {
        guard let url = videoURL else { return }
        Task {
            let rawCG: CGImage?
            if isImageMode {
                let tpl = selectedTemplate
                let dur = imageDuration
                let settings = previewSettingsForImage()
                rawCG = await Task.detached(priority: .userInitiated) {
                    try? ImageLiveRenderer.renderCoverCGImage(
                        sourceURL: url, template: tpl, duration: dur,
                        settings: settings, colorGrade: .identity, autoFilterParams: [])
                }.value
            } else {
                let t   = CMTime(seconds: coverTime, preferredTimescale: 600)
                let gen = AVAssetImageGenerator(asset: AVAsset(url: url))
                gen.appliesPreferredTrackTransform = true
                gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
                rawCG = (try? await gen.image(at: t))?.image
            }
            guard let raw = rawCG else { return }
            let params = await Task.detached(priority: .background) {
                ColorGrade.computeAutoFilterParams(from: raw)
            }.value
            autoFilterParams = params
            scheduleGradePreview()
            updatePlayerComposition()
        }
    }

    func updatePlayerComposition() {
        guard let playerItem = player?.currentItem, let asset = asset else { return }
        let isActive = !colorGrade.isIdentity || !autoFilterParams.isEmpty
        if isActive {
            let grade = colorGrade; let afp = autoFilterParams
            let comp = AVMutableVideoComposition(
                asset: asset,
                applyingCIFiltersWithHandler: { request in
                    let src = request.sourceImage.clampedToExtent()
                    let out = grade.apply(to: src, autoParams: afp)
                    request.finish(with: out.cropped(to: request.sourceImage.extent), context: nil)
                }
            )
            playerItem.videoComposition = comp
        } else {
            playerItem.videoComposition = nil
        }
    }

    // ── Preset helpers ──────────────────────────────────────────────────────────

    func markCustom() { platformPreset = .custom; activeCustomPreset = nil }

    func applyPlatformPreset(_ preset: PlatformPreset) {
        platformPreset = preset; activeCustomPreset = nil
        if preset != .custom {
            exportSettings = preset.recommended
            if !processor.isHDR { exportSettings.exportHDR = false }
            if isImageMode, let maxDur = preset.maxDuration, imageDuration > maxDur {
                imageDuration = maxDur
                onImageTemplateParameterChanged()
            }
        }
    }

    func applyCustomPreset(_ preset: SavedPreset) {
        activeCustomPreset = preset; platformPreset = preset.platform; exportSettings = preset.settings
    }

    func commitSavePreset() {
        let name = newPresetName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let p = SavedPreset(name: name, settings: exportSettings, platform: platformPreset)
        presetStore.add(p); activeCustomPreset = p; newPresetName = ""; showingSaveField = false
    }

    // ── Loop preview ────────────────────────────────────────────────────────────

    func startLoopPreview() {
        guard let player = player else { return }
        if let obs = loopObserver { player.removeTimeObserver(obs); loopObserver = nil }
        let startCM  = CMTime(seconds: startTime, preferredTimescale: 600)
        let endCM    = CMTime(seconds: max(endTime, startTime + 0.05), preferredTimescale: 600)
        let playRate: Float = (!isImageMode && slowMotionEnabled) ? 0.5 : 1.0
        player.seek(to: startCM, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
            player.playImmediately(atRate: playRate)
        }
        let capturedStart = startTime; let capturedRate = playRate
        loopObserver = player.addBoundaryTimeObserver(forTimes: [NSValue(time: endCM)], queue: .main) { [weak player] in
            player?.seek(to: CMTime(seconds: capturedStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            player?.playImmediately(atRate: capturedRate)
        }
    }

    func stopLoopPreview() {
        if let obs = loopObserver { player?.removeTimeObserver(obs); loopObserver = nil }
        player?.pause()
    }

    func seekToCover() {
        let t = CMTime(seconds: coverTime, preferredTimescale: 600)
        player?.seek(to: t, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // ── Start/End time change handlers ──────────────────────────────────────────

    func onClipBoundaryChanged() {
        guard !isImageMode else { return }
        if isLoopPreview { startLoopPreview() }
        if autoEnhanceEnabled {
            autoEnhanceEnabled = false; autoFilterParams = []
            scheduleGradePreview(); updatePlayerComposition()
        }
    }

    // ── Image template helpers ──────────────────────────────────────────────────

    var currentCategoryTemplates: [ImageMotionTemplate] {
        ImageMotionTemplate.templates(for: selectedTemplateCategory)
    }

    func selectTemplateCategory(_ category: TemplateCategory) {
        selectedTemplateCategory = category
        let templates = ImageMotionTemplate.templates(for: category)
        if let first = templates.first {
            if !templates.contains(selectedTemplate) {
                selectedTemplate = first
            }
            if isImageMode {
                refreshImagePreview(preferCachedAI: useGeminiAIForTemplates)
            }
        }
    }

    func selectImageTemplate(_ template: ImageMotionTemplate) {
        selectedTemplateCategory = template.category
        selectedTemplate = template
        guard isImageMode else { return }
        refreshImagePreview(preferCachedAI: useGeminiAIForTemplates)
    }

    func onImageTemplateParameterChanged() {
        guard isImageMode else { return }
        startTime = 0
        endTime = imageDuration
        coverTime = imageDuration * selectedTemplate.coverFraction
        refreshImagePreview(preferCachedAI: useGeminiAIForTemplates)
    }

    func generateAITemplatePreview() {
        guard isImageMode, let url = videoURL else { return }
        guard hasGeminiAPIKey else {
            showGeminiSettings = true
            return
        }
        let tpl = selectedTemplate
        let dur = imageDuration
        imagePreviewTask?.cancel()
        imagePreviewTask = Task {
            do {
                isRenderingPreview = true
                processor.statusMessage = L10n.shared.statusCallingGemini
                let rawAI = try await getOrGenerateAIRawVideo(sourceURL: url, template: tpl)
                guard !Task.isCancelled else { isRenderingPreview = false; return }
                processor.statusMessage = L10n.shared.statusNormalizingAI
                let previewURL = try await ImageLiveRenderer.normalizeGeneratedVideo(
                    rawVideoURL: rawAI,
                    sourceImageURL: url,
                    targetDuration: dur,
                    settings: previewSettingsForImage(),
                    colorGrade: .identity,
                    autoFilterParams: []
                )
                guard !Task.isCancelled else { isRenderingPreview = false; return }
                aiNormalizedPreviewCache[previewCacheKey(url: url, template: tpl, duration: dur, ai: true)] = previewURL
                attachPreviewPlayer(previewURL: previewURL, duration: dur, coverFraction: tpl.coverFraction)
                processor.statusMessage = L10n.shared.aiPreviewReady
                isRenderingPreview = false
            } catch {
                isRenderingPreview = false
                processor.statusMessage = ""
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }

    private func refreshImagePreview(preferCachedAI: Bool) {
        guard isImageMode, let url = videoURL else { return }
        let tpl = selectedTemplate
        let dur = imageDuration

        if preferCachedAI {
            let aiPrevKey = previewCacheKey(url: url, template: tpl, duration: dur, ai: true)
            if let cachedAI = aiNormalizedPreviewCache[aiPrevKey],
               FileManager.default.fileExists(atPath: cachedAI.path) {
                attachPreviewPlayer(previewURL: cachedAI, duration: dur, coverFraction: tpl.coverFraction)
                return
            }
            if let rawAI = aiRawVideoCache[aiCacheKey(url: url, template: tpl)],
               FileManager.default.fileExists(atPath: rawAI.path) {
                imagePreviewTask?.cancel()
                imagePreviewTask = Task {
                    isRenderingPreview = true
                    processor.statusMessage = L10n.shared.statusNormalizingAI
                    if let normalized = try? await ImageLiveRenderer.normalizeGeneratedVideo(
                        rawVideoURL: rawAI, sourceImageURL: url, targetDuration: dur,
                        settings: previewSettingsForImage(), colorGrade: .identity, autoFilterParams: []
                    ), !Task.isCancelled {
                        aiNormalizedPreviewCache[aiPrevKey] = normalized
                        attachPreviewPlayer(previewURL: normalized, duration: dur, coverFraction: tpl.coverFraction)
                    }
                    processor.statusMessage = ""
                    isRenderingPreview = false
                }
                return
            }
        }

        let localKey = previewCacheKey(url: url, template: tpl, duration: dur, ai: false)
        if let cachedLocal = localPreviewCache[localKey],
           FileManager.default.fileExists(atPath: cachedLocal.path) {
            attachPreviewPlayer(previewURL: cachedLocal, duration: dur, coverFraction: tpl.coverFraction)
            return
        }

        imagePreviewTask?.cancel()
        imagePreviewTask = Task {
            isRenderingPreview = true
            processor.statusMessage = L10n.shared.statusRenderingPreview
            do {
                let previewURL = try await ImageLiveRenderer.renderLocalVideo(
                    sourceURL: url,
                    template: tpl,
                    duration: dur,
                    settings: previewSettingsForImage(),
                    colorGrade: .identity,
                    autoFilterParams: []
                )
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: previewURL)
                    isRenderingPreview = false
                    return
                }
                localPreviewCache[localKey] = previewURL
                attachPreviewPlayer(previewURL: previewURL, duration: dur, coverFraction: tpl.coverFraction)
                processor.statusMessage = ""
                isRenderingPreview = false
            } catch is CancellationError {
                isRenderingPreview = false
            } catch {
                isRenderingPreview = false
                processor.statusMessage = ""
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }

    private func attachPreviewPlayer(previewURL: URL, duration: Double, coverFraction: Double) {
        stopLoopPreview()
        let avAsset = AVAsset(url: previewURL)
        asset = avAsset
        player = AVPlayer(url: previewURL)
        processor.duration = duration
        startTime = 0
        endTime = duration
        coverTime = duration * coverFraction
        updatePlayerComposition()
        isLoopPreview = true
        startLoopPreview()
    }

    private func previewSettingsForImage() -> ExportSettings {
        ExportSettings(
            codec: .h264,
            resolution: .p720,
            quality: .high,
            frameRate: .fps30,
            exportHDR: false,
            muteAudio: true
        )
    }

    private func aiCacheKey(url: URL, template: ImageMotionTemplate) -> String {
        "\(url.path)|\(template.rawValue)"
    }

    private func previewCacheKey(url: URL, template: ImageMotionTemplate, duration: Double, ai: Bool) -> String {
        String(format: "%@|%@|%.2f|%@", url.path, template.rawValue, duration, ai ? "ai" : "local")
    }

    // ── File management ─────────────────────────────────────────────────────────

    func openVideoFile() {
        let panel = NSOpenPanel()
        var types: [UTType] = [
            .movie, .mpeg4Movie, .quickTimeMovie,
            .image, .jpeg, .png, .heic
        ]
        if let m4v = UTType(filenameExtension: "m4v") { types.append(m4v) }
        if let webp = UTType(filenameExtension: "webp") { types.append(webp) }
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories    = false
        if panel.runModal() == .OK { panel.urls.forEach { addToQueue($0) } }
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        var anyHandled = false
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url  = URL(dataRepresentation: data, relativeTo: nil),
                      FileQueueItem.supportedExtensions.contains(url.pathExtension.lowercased()) else { return }
                Task { @MainActor in self.addToQueue(url) }
            }
            anyHandled = true
        }
        return anyHandled
    }

    func openExternalURL(_ url: URL) {
        guard FileQueueItem.supportedExtensions.contains(url.pathExtension.lowercased()) else { return }
        addToQueue(url)
    }

    private func addToQueue(_ url: URL) {
        if let existing = fileQueue.firstIndex(where: { $0.url == url }) {
            switchToFile(at: existing); return
        }
        fileQueue.append(FileQueueItem(url: url))
        switchToFile(at: fileQueue.count - 1)
    }

    func switchToFile(at index: Int) {
        guard index >= 0, index < fileQueue.count else { return }
        currentQueueIndex = index
        let item = fileQueue[index]
        if item.isImage {
            loadImageContent(url: item.url)
        } else {
            loadVideoContent(url: item.url)
        }
    }

    func removeFromQueue(index: Int) {
        guard index >= 0, index < fileQueue.count else { return }
        fileQueue.remove(at: index)
        if fileQueue.isEmpty {
            currentQueueIndex = -1
            player = nil; videoURL = nil; asset = nil; isImageMode = false
            stopLoopPreview()
        } else {
            let next = min(index, fileQueue.count - 1)
            if currentQueueIndex == index {
                switchToFile(at: next)
            } else if index < currentQueueIndex {
                currentQueueIndex -= 1
            }
        }
    }

    func trashQueueFile(index: Int) {
        guard index >= 0, index < fileQueue.count else { return }
        let url = fileQueue[index].url
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        removeFromQueue(index: index)
    }

    private func loadImageContent(url: URL) {
        imagePreviewTask?.cancel()
        stopLoopPreview()
        isImageMode = true
        if platformPreset == .custom && activeCustomPreset == nil {
            applyPlatformPreset(.xiaohongshu)
        }
        processor.isHDR = false
        exportSettings.exportHDR = false
        colorGrade = .identity; autoEnhanceEnabled = false; autoFilterParams = []
        gradedCoverPreview = nil; gradePreviewTask?.cancel()
        videoURL = url; coverFramePreview = nil; coverPreviewTask?.cancel()
        thumbnails = []
        slowMotionEnabled = false

        if let ci = try? ImageLiveRenderer.loadOrientedCIImage(from: url) {
            isPortraitVideo = ci.extent.height > ci.extent.width
        } else {
            isPortraitVideo = false
        }

        startTime = 0
        endTime = imageDuration
        coverTime = imageDuration * selectedTemplate.coverFraction
        refreshImagePreview(preferCachedAI: useGeminiAIForTemplates)
    }

    private func loadVideoContent(url: URL) {
        imagePreviewTask?.cancel()
        let wasLooping = isLoopPreview          // ← preserve across file switch
        stopLoopPreview(); platformPreset = .custom
        isImageMode = false
        exportSettings.exportHDR = false; activeCustomPreset = nil
        colorGrade = .identity; autoEnhanceEnabled = false; autoFilterParams = []
        gradedCoverPreview = nil; gradePreviewTask?.cancel()
        videoURL = url; coverFramePreview = nil; coverPreviewTask?.cancel()
        isPortraitVideo = false
        let avAsset = AVAsset(url: url)
        asset = avAsset; player = AVPlayer(url: url); player?.pause()
        Task {
            _ = await processor.loadAsset(url: url)
            exportSettings.exportHDR = processor.isHDR
            if processor.isHDR { exportSettings.codec = .hevc }
            startTime = 0; endTime = min(processor.duration, 3.0); coverTime = 0
            thumbnails = await ThumbnailGenerator.generateThumbnails(asset: avAsset)
            if let tracks = try? await avAsset.loadTracks(withMediaType: .video),
               let track = tracks.first,
               let naturalSize = try? await track.load(.naturalSize),
               let transform   = try? await track.load(.preferredTransform) {
                let t = naturalSize.applying(transform)
                isPortraitVideo = abs(t.height) > abs(t.width)
            }
            // Restart loop if it was running before the file switch
            if wasLooping { isLoopPreview = true; startLoopPreview() }
        }
    }

    // ── Image template export pipeline ──────────────────────────────────────────

    private func getOrGenerateAIRawVideo(sourceURL: URL, template: ImageMotionTemplate) async throws -> URL {
        let key = aiCacheKey(url: sourceURL, template: template)
        if let existing = aiRawVideoCache[key], FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }
        let generated = try await GeminiVideoService.generateVideo(
            sourceImageURL: sourceURL,
            template: template,
            apiKey: effectiveGeminiAPIKey
        )
        aiRawVideoCache[key] = generated
        return generated
    }

    private func renderImageTemplateOutput(
        sourceURL: URL,
        template: ImageMotionTemplate,
        useAI: Bool
    ) async throws -> (cover: CGImage, videoURL: URL, coverOffset: Double) {
        let dur = imageDuration
        let settings = exportSettings
        let grade = colorGrade
        let afp = autoFilterParams

        if useAI && hasGeminiAPIKey {
            processor.statusMessage = L10n.shared.statusCallingGemini
            let rawAI = try await getOrGenerateAIRawVideo(sourceURL: sourceURL, template: template)
            processor.statusMessage = L10n.shared.statusNormalizingAI
            let normalizedURL = try await ImageLiveRenderer.normalizeGeneratedVideo(
                rawVideoURL: rawAI,
                sourceImageURL: sourceURL,
                targetDuration: dur,
                settings: settings,
                colorGrade: grade,
                autoFilterParams: afp
            )
            let aiAsset = AVAsset(url: normalizedURL)
            let aiDur = max(0.2, CMTimeGetSeconds(try await aiAsset.load(.duration)))
            let coverSec = min(max(0, aiDur * template.coverFraction), max(0, aiDur - 0.05))
            let coverCG = try await processor.extractCoverFrame(
                asset: aiAsset,
                at: CMTime(seconds: coverSec, preferredTimescale: 600),
                exportHDR: false
            )
            return (cover: coverCG, videoURL: normalizedURL, coverOffset: coverSec)
        } else {
            let renderedURL = try await ImageLiveRenderer.renderLocalVideo(
                sourceURL: sourceURL,
                template: template,
                duration: dur,
                settings: settings,
                colorGrade: grade,
                autoFilterParams: afp
            )
            let coverCG = try await Task.detached(priority: .userInitiated) {
                try ImageLiveRenderer.renderCoverCGImage(
                    sourceURL: sourceURL,
                    template: template,
                    duration: dur,
                    settings: settings,
                    colorGrade: grade,
                    autoFilterParams: afp
                )
            }.value
            return (cover: coverCG, videoURL: renderedURL, coverOffset: dur * template.coverFraction)
        }
    }

    private func templateBaseFileName(sourceURL: URL, template: ImageMotionTemplate) -> String {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        return "\(stem)_\(template.slug)"
    }

    private func pickSaveDirectory() -> URL? {
        let openPanel = NSOpenPanel()
        openPanel.title = "Choose Save Location"
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        return openPanel.runModal() == .OK ? openPanel.url : nil
    }

    // ── Export ───────────────────────────────────────────────────────────────────

    func exportLivePhoto() {
        let l10n = L10n.shared
        if isImageMode {
            guard let sourceURL = videoURL else { return }
            let template = selectedTemplate
            let useAI = useGeminiAIForTemplates && hasGeminiAPIKey
            Task {
                do {
                    guard let saveDir = pickSaveDirectory() else {
                        processor.statusMessage = l10n.statusExportCancelled
                        return
                    }
                    processor.isProcessing = true
                    processor.progress = 0.15
                    processor.statusMessage = l10n.statusExportingClip
                    let rendered = try await renderImageTemplateOutput(
                        sourceURL: sourceURL, template: template, useAI: useAI)
                    processor.progress = 0.85
                    processor.statusMessage = l10n.statusCreatingPair
                    let creator = LivePhotoCreator()
                    let baseName = templateBaseFileName(sourceURL: sourceURL, template: template)
                    let result = try await creator.createLivePhoto(
                        coverImage: rendered.cover,
                        videoURL: rendered.videoURL,
                        outputDirectory: saveDir,
                        coverOffset: rendered.coverOffset,
                        baseName: baseName
                    )
                    try? FileManager.default.removeItem(at: rendered.videoURL)
                    processor.isProcessing = false
                    processor.progress = 1.0
                    processor.statusMessage = l10n.statusSaved(
                        img: result.imageURL.lastPathComponent,
                        vid: result.videoURL.lastPathComponent)
                    NSWorkspace.shared.selectFile(result.imageURL.path, inFileViewerRootedAtPath: saveDir.path)
                } catch {
                    processor.isProcessing = false
                    processor.statusMessage = ""
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
            return
        }

        guard let asset = asset else { return }
        Task {
            do {
                processor.isProcessing = true; processor.statusMessage = l10n.statusExtractingCover; processor.progress = 0
                let coverCM = CMTime(seconds: coverTime, preferredTimescale: 600)
                let rawCoverImage = try await processor.extractCoverFrame(asset: asset, at: coverCM, exportHDR: exportSettings.exportHDR)
                let cgImage = colorGrade.apply(to: rawCoverImage, autoParams: autoFilterParams)
                processor.statusMessage = l10n.statusExportingClip; processor.progress = 0.1
                let exportedURL = try await processor.exportVideo(
                    asset: asset,
                    startTime: CMTime(seconds: startTime, preferredTimescale: 600),
                    endTime:   CMTime(seconds: endTime,   preferredTimescale: 600),
                    settings: exportSettings,
                    colorGrade: colorGrade,
                    autoFilterParams: autoFilterParams,
                    slowMotion: slowMotionEnabled)

                guard let saveDir = pickSaveDirectory() else {
                    processor.isProcessing = false; processor.statusMessage = l10n.statusExportCancelled; return
                }
                // Slow motion doubles duration → cover offset doubles too
                let rawOffset = coverTime - startTime
                let coverOffset = slowMotionEnabled ? rawOffset * 2.0 : rawOffset
                let creator = LivePhotoCreator()
                let result  = try await creator.createLivePhoto(coverImage: cgImage, videoURL: exportedURL, outputDirectory: saveDir, coverOffset: coverOffset)
                try? FileManager.default.removeItem(at: exportedURL)
                processor.isProcessing = false; processor.progress = 1.0
                processor.statusMessage = l10n.statusSaved(img: result.imageURL.lastPathComponent, vid: result.videoURL.lastPathComponent)
                NSWorkspace.shared.selectFile(result.imageURL.path, inFileViewerRootedAtPath: saveDir.path)
            } catch {
                processor.isProcessing = false; processor.statusMessage = ""
                errorMessage = error.localizedDescription; showError = true
            }
        }
    }

    func exportAndImportToPhotos() {
        let l10n = L10n.shared
        if isImageMode {
            guard let sourceURL = videoURL else { return }
            let template = selectedTemplate
            let useAI = useGeminiAIForTemplates && hasGeminiAPIKey
            Task {
                do {
                    processor.isProcessing = true
                    processor.progress = 0.15
                    processor.statusMessage = l10n.statusExportingClip
                    let rendered = try await renderImageTemplateOutput(
                        sourceURL: sourceURL, template: template, useAI: useAI)
                    processor.statusMessage = l10n.statusCreatingPair
                    processor.progress = 0.80
                    let tempDir = FileManager.default.temporaryDirectory
                        .appendingPathComponent("LivePhotoMaker_\(UUID().uuidString)")
                    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                    let creator = LivePhotoCreator()
                    let result = try await creator.createLivePhoto(
                        coverImage: rendered.cover,
                        videoURL: rendered.videoURL,
                        outputDirectory: tempDir,
                        coverOffset: rendered.coverOffset
                    )
                    processor.statusMessage = l10n.statusImporting
                    processor.progress = 0.92
                    try await creator.importToPhotos(imageURL: result.imageURL, videoURL: result.videoURL)
                    try? FileManager.default.removeItem(at: tempDir)
                    try? FileManager.default.removeItem(at: rendered.videoURL)
                    processor.isProcessing = false
                    processor.progress = 1.0
                    processor.statusMessage = l10n.statusSavedToPhotos
                } catch {
                    processor.isProcessing = false
                    processor.statusMessage = ""
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
            return
        }

        guard let asset = asset else { return }
        Task {
            do {
                processor.isProcessing = true; processor.statusMessage = l10n.statusExtractingCover; processor.progress = 0
                let coverCM = CMTime(seconds: coverTime, preferredTimescale: 600)
                let rawCoverImage = try await processor.extractCoverFrame(asset: asset, at: coverCM, exportHDR: exportSettings.exportHDR)
                let cgImage = colorGrade.apply(to: rawCoverImage, autoParams: autoFilterParams)
                processor.progress = 0.1
                let exportedURL = try await processor.exportVideo(
                    asset: asset,
                    startTime: CMTime(seconds: startTime, preferredTimescale: 600),
                    endTime:   CMTime(seconds: endTime,   preferredTimescale: 600),
                    settings: exportSettings,
                    colorGrade: colorGrade,
                    autoFilterParams: autoFilterParams,
                    slowMotion: slowMotionEnabled)
                processor.statusMessage = l10n.statusCreatingPair; processor.progress = 0.85
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("LivePhotoMaker_\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                let rawOffset = coverTime - startTime
                let coverOffset = slowMotionEnabled ? rawOffset * 2.0 : rawOffset
                let creator = LivePhotoCreator()
                let result  = try await creator.createLivePhoto(coverImage: cgImage, videoURL: exportedURL, outputDirectory: tempDir, coverOffset: coverOffset)
                processor.statusMessage = l10n.statusImporting; processor.progress = 0.95
                try await creator.importToPhotos(imageURL: result.imageURL, videoURL: result.videoURL)
                try? FileManager.default.removeItem(at: tempDir)
                try? FileManager.default.removeItem(at: exportedURL)
                processor.isProcessing = false; processor.progress = 1.0
                processor.statusMessage = l10n.statusSavedToPhotos
            } catch {
                processor.isProcessing = false; processor.statusMessage = ""
                errorMessage = error.localizedDescription; showError = true
            }
        }
    }

    func batchExportAllTemplates() {
        let templates = currentCategoryTemplates
        guard isImageMode, !templates.isEmpty, let sourceURL = videoURL else { return }
        let l10n = L10n.shared
        let useAI = useGeminiAIForTemplates && hasGeminiAPIKey
        Task {
            do {
                guard let saveDir = pickSaveDirectory() else {
                    processor.statusMessage = l10n.statusExportCancelled
                    return
                }
                processor.isProcessing = true
                processor.progress = 0
                let creator = LivePhotoCreator()
                var firstImageURL: URL?

                for (idx, tpl) in templates.enumerated() {
                    processor.statusMessage = l10n.statusRenderingTemplate(idx + 1, templates.count, tpl.displayName)
                    processor.progress = Double(idx) / Double(templates.count)
                    let rendered = try await renderImageTemplateOutput(
                        sourceURL: sourceURL, template: tpl, useAI: useAI)
                    let baseName = templateBaseFileName(sourceURL: sourceURL, template: tpl)
                    let result = try await creator.createLivePhoto(
                        coverImage: rendered.cover,
                        videoURL: rendered.videoURL,
                        outputDirectory: saveDir,
                        coverOffset: rendered.coverOffset,
                        baseName: baseName
                    )
                    if firstImageURL == nil { firstImageURL = result.imageURL }
                    try? FileManager.default.removeItem(at: rendered.videoURL)
                }

                processor.isProcessing = false
                processor.progress = 1.0
                processor.statusMessage = l10n.statusBatchSaved(count: templates.count)
                if let first = firstImageURL {
                    NSWorkspace.shared.selectFile(first.path, inFileViewerRootedAtPath: saveDir.path)
                }
            } catch {
                processor.isProcessing = false
                processor.statusMessage = ""
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }

    func batchSaveAllTemplatesToPhotos() {
        let templates = currentCategoryTemplates
        guard isImageMode, !templates.isEmpty, let sourceURL = videoURL else { return }
        let l10n = L10n.shared
        let useAI = useGeminiAIForTemplates && hasGeminiAPIKey
        Task {
            do {
                processor.isProcessing = true
                processor.progress = 0
                let creator = LivePhotoCreator()
                let tempDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("LivePhotoMaker_Batch_\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: tempDir) }

                for (idx, tpl) in templates.enumerated() {
                    processor.statusMessage = l10n.statusRenderingTemplate(idx + 1, templates.count, tpl.displayName)
                    processor.progress = Double(idx) / Double(templates.count)
                    let rendered = try await renderImageTemplateOutput(
                        sourceURL: sourceURL, template: tpl, useAI: useAI)
                    let baseName = templateBaseFileName(sourceURL: sourceURL, template: tpl)
                    let result = try await creator.createLivePhoto(
                        coverImage: rendered.cover,
                        videoURL: rendered.videoURL,
                        outputDirectory: tempDir,
                        coverOffset: rendered.coverOffset,
                        baseName: baseName
                    )
                    try await creator.importToPhotos(imageURL: result.imageURL, videoURL: result.videoURL)
                    try? FileManager.default.removeItem(at: rendered.videoURL)
                }

                processor.isProcessing = false
                processor.progress = 1.0
                processor.statusMessage = l10n.statusBatchSavedToPhotos(count: templates.count)
            } catch {
                processor.isProcessing = false
                processor.statusMessage = ""
                errorMessage = error.localizedDescription
                showError = true
            }
        }
    }
}
