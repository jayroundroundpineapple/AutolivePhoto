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
    var loopObserver: Any? = nil

    private var cancellables = Set<AnyCancellable>()

    init() {
        // Forward nested ObservableObject changes so SwiftUI picks them up.
        processor.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)

        presetStore.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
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
        guard active, let url = videoURL else { gradedCoverPreview = nil; return }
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
            let t   = CMTime(seconds: coverTime, preferredTimescale: 600)
            let gen = AVAssetImageGenerator(asset: AVAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
            guard let (raw, _) = try? await gen.image(at: t) else { return }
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
        let playRate: Float = slowMotionEnabled ? 0.5 : 1.0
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
        if isLoopPreview { startLoopPreview() }
        if autoEnhanceEnabled {
            autoEnhanceEnabled = false; autoFilterParams = []
            scheduleGradePreview(); updatePlayerComposition()
        }
    }

    // ── File management ─────────────────────────────────────────────────────────

    func openVideoFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie, .mpeg4Movie, .quickTimeMovie,
                                     UTType(filenameExtension: "m4v") ?? .movie]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories    = false
        if panel.runModal() == .OK { panel.urls.forEach { addToQueue($0) } }
    }

    func handleDrop(providers: [NSItemProvider]) -> Bool {
        let supported = ["mov", "mp4", "m4v", "avi", "mkv"]
        var anyHandled = false
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url  = URL(dataRepresentation: data, relativeTo: nil),
                      supported.contains(url.pathExtension.lowercased()) else { return }
                Task { @MainActor in self.addToQueue(url) }
            }
            anyHandled = true
        }
        return anyHandled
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
        loadVideoContent(url: fileQueue[index].url)
    }

    func removeFromQueue(index: Int) {
        guard index >= 0, index < fileQueue.count else { return }
        fileQueue.remove(at: index)
        if fileQueue.isEmpty {
            currentQueueIndex = -1
            player = nil; videoURL = nil; asset = nil
        } else {
            let next = min(index, fileQueue.count - 1)
            if currentQueueIndex == index {
                currentQueueIndex = next
                loadVideoContent(url: fileQueue[next].url)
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

    private func loadVideoContent(url: URL) {
        let wasLooping = isLoopPreview          // ← preserve across file switch
        stopLoopPreview(); platformPreset = .custom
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

    // ── Export ───────────────────────────────────────────────────────────────────

    func exportLivePhoto() {
        guard let asset = asset else { return }
        let l10n = L10n.shared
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

                let openPanel = NSOpenPanel()
                openPanel.title = "Choose Save Location"
                openPanel.canChooseFiles = false; openPanel.canChooseDirectories = true; openPanel.canCreateDirectories = true
                guard openPanel.runModal() == .OK, let saveDir = openPanel.url else {
                    processor.isProcessing = false; processor.statusMessage = l10n.statusExportCancelled; return
                }
                // Slow motion doubles duration → cover offset doubles too
                let rawOffset = coverTime - startTime
                let coverOffset = slowMotionEnabled ? rawOffset * 2.0 : rawOffset
                let creator = LivePhotoCreator()
                let result  = try await creator.createLivePhoto(coverImage: cgImage, videoURL: exportedURL, outputDirectory: saveDir, coverOffset: coverOffset)
                try? FileManager.default.removeItem(at: exportedURL)
                processor.isProcessing = false; processor.progress = 1.0
                processor.statusMessage = "Saved! \(result.imageURL.lastPathComponent) + \(result.videoURL.lastPathComponent)"
                NSWorkspace.shared.selectFile(result.imageURL.path, inFileViewerRootedAtPath: saveDir.path)
            } catch {
                processor.isProcessing = false; processor.statusMessage = ""
                errorMessage = error.localizedDescription; showError = true
            }
        }
    }

    func exportAndImportToPhotos() {
        guard let asset = asset else { return }
        let l10n = L10n.shared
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
}
