import AVFoundation
import CoreImage
import CoreVideo
import AppKit
import UniformTypeIdentifiers

@MainActor
class VideoProcessor: ObservableObject {
    @Published var isHDR = false
    @Published var duration: Double = 0
    @Published var progress: Double = 0
    @Published var statusMessage = ""
    @Published var isProcessing = false

    private var hdrTransferFunction: CFString?

    func loadAsset(url: URL) async -> AVAsset {
        let asset = AVAsset(url: url)
        do {
            let dur = try await asset.load(.duration)
            self.duration = CMTimeGetSeconds(dur)
            let detected = await detectHDR(asset: asset)
            self.isHDR = detected
        } catch {
            statusMessage = "Failed to load video: \(error.localizedDescription)"
        }
        return asset
    }

    func detectHDR(asset: AVAsset) async -> Bool {
        do {
            let tracks = try await asset.loadTracks(withMediaType: .video)
            guard let track = tracks.first else { return false }
            let descriptions = try await track.load(.formatDescriptions)
            for desc in descriptions {
                let formatDesc = desc as CMFormatDescription
                if let extensions = CMFormatDescriptionGetExtensions(formatDesc) as? [String: Any] {
                    if let tf = extensions[kCVImageBufferTransferFunctionKey as String] as? String {
                        let hlg = kCVImageBufferTransferFunction_ITU_R_2100_HLG as String
                        let pq = kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String
                        if tf == hlg || tf == pq {
                            hdrTransferFunction = tf as CFString
                            return true
                        }
                    }
                }
            }
        } catch {
            statusMessage = "Could not detect HDR: \(error.localizedDescription)"
        }
        return false
    }

    func extractCoverFrame(asset: AVAsset, at time: CMTime, exportHDR: Bool = false) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        if exportHDR, #available(macOS 15.0, *) {
            generator.dynamicRangePolicy = .matchSource
        }
        let (cgImage, _) = try await generator.image(at: time)
        return cgImage
    }

    func saveCoverImage(_ cgImage: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.heic.identifier as CFString,
            1,
            nil
        ) else {
            throw LivePhotoError.failedToCreateImageDestination
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        if !CGImageDestinationFinalize(destination) {
            throw LivePhotoError.failedToWriteImage
        }
    }

    func exportVideo(
        asset: AVAsset,
        startTime: CMTime,
        endTime: CMTime,
        settings: ExportSettings,
        colorGrade: ColorGrade = .identity,
        autoFilterParams: [(name: String, params: [String: Any])] = [],
        slowMotion: Bool = false
    ) async throws -> URL {
        isProcessing = true
        progress = 0
        statusMessage = L10n.shared.statusExportingVideo

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")

        let needsGrade = !colorGrade.isIdentity || !autoFilterParams.isEmpty
        var presetName = resolveAVPreset(settings: settings)
        if (needsGrade || slowMotion) && presetName == AVAssetExportPresetPassthrough {
            presetName = AVAssetExportPresetHighestQuality
        }

        // Slow motion: wrap asset in AVMutableComposition, scale 1× → 2× duration (0.5× speed)
        let exportAsset: AVAsset
        if slowMotion {
            exportAsset = try await buildSlowMotionComposition(
                asset: asset, startTime: startTime, endTime: endTime,
                muteAudio: settings.muteAudio)
            // Export the full composition (already trimmed + scaled)
            try await exportWithExportSession(
                asset: exportAsset,
                startTime: .zero,
                endTime: exportAsset.load(.duration),
                presetName: presetName,
                outputURL: outputURL,
                muteAudio: settings.muteAudio,
                colorGrade: needsGrade ? colorGrade : .identity,
                autoFilterParams: needsGrade ? autoFilterParams : []
            )
        } else {
            try await exportWithExportSession(
                asset: asset,
                startTime: startTime,
                endTime: endTime,
                presetName: presetName,
                outputURL: outputURL,
                muteAudio: settings.muteAudio,
                colorGrade: needsGrade ? colorGrade : .identity,
                autoFilterParams: needsGrade ? autoFilterParams : []
            )
        }

        isProcessing = false
        progress = 1.0
        statusMessage = L10n.shared.statusExportComplete
        return outputURL
    }

    /// Build a slow-motion composition: extract [startTime, endTime] clip then scale to 0.5× speed.
    private func buildSlowMotionComposition(
        asset: AVAsset,
        startTime: CMTime,
        endTime: CMTime,
        muteAudio: Bool
    ) async throws -> AVMutableComposition {
        let composition = AVMutableComposition()
        let clipRange   = CMTimeRange(start: startTime, end: endTime)

        // Video track
        if let srcVideo = try await asset.loadTracks(withMediaType: .video).first {
            let compVideo = composition.addMutableTrack(withMediaType: .video,
                                                        preferredTrackID: kCMPersistentTrackID_Invalid)!
            try compVideo.insertTimeRange(clipRange, of: srcVideo, at: .zero)
            compVideo.preferredTransform = try await srcVideo.load(.preferredTransform)
        }
        // Audio track (skip if muted)
        if !muteAudio,
           let srcAudio = try? await asset.loadTracks(withMediaType: .audio).first {
            let compAudio = composition.addMutableTrack(withMediaType: .audio,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid)!
            try? compAudio.insertTimeRange(clipRange, of: srcAudio, at: .zero)
        }
        // Scale 1× clip to 2× duration = 0.5× playback speed
        let clipDuration = CMTimeSubtract(endTime, startTime)
        composition.scaleTimeRange(CMTimeRange(start: .zero, duration: clipDuration),
                                   toDuration: CMTimeMultiplyByFloat64(clipDuration, multiplier: 2.0))
        return composition
    }

    private func resolveAVPreset(settings: ExportSettings) -> String {
        if settings.quality == .source || settings.resolution == .source {
            return AVAssetExportPresetPassthrough
        }

        let hdr = isHDR && settings.exportHDR

        switch (settings.codec, settings.resolution) {
        case (.hevc, .p1080):
            return hdr ? AVAssetExportPresetHEVC1920x1080 : AVAssetExportPreset1920x1080
        case (.hevc, .p2160):
            return hdr ? AVAssetExportPresetHEVC3840x2160 : AVAssetExportPreset3840x2160
        case (.hevc, .p720):
            return AVAssetExportPreset1280x720
        case (.h264, .p720):
            return AVAssetExportPreset1280x720
        case (.h264, .p1080):
            return settings.quality == .low ? AVAssetExportPreset1920x1080 : AVAssetExportPresetHighestQuality
        case (.h264, .p2160):
            return AVAssetExportPreset3840x2160
        default:
            return AVAssetExportPresetHighestQuality
        }
    }

    private func exportWithExportSession(
        asset: AVAsset,
        startTime: CMTime,
        endTime: CMTime,
        presetName: String,
        outputURL: URL,
        muteAudio: Bool = false,
        colorGrade: ColorGrade = .identity,
        autoFilterParams: [(name: String, params: [String: Any])] = []
    ) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: presetName) else {
            throw LivePhotoError.exportSessionCreationFailed
        }

        session.outputURL = outputURL
        session.outputFileType = .mov
        session.shouldOptimizeForNetworkUse = false
        session.timeRange = CMTimeRange(start: startTime, end: endTime)

        if !colorGrade.isIdentity || !autoFilterParams.isEmpty {
            let grade = colorGrade
            let afp   = autoFilterParams
            let composition = AVMutableVideoComposition(
                asset: asset,
                applyingCIFiltersWithHandler: { request in
                    let src = request.sourceImage.clampedToExtent()
                    let out = grade.apply(to: src, autoParams: afp)
                    request.finish(with: out.cropped(to: request.sourceImage.extent),
                                   context: nil)
                }
            )
            session.videoComposition = composition
        }

        if muteAudio {
            let audioTracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
            if !audioTracks.isEmpty {
                let params: [AVMutableAudioMixInputParameters] = audioTracks.map { track in
                    let p = AVMutableAudioMixInputParameters(track: track)
                    p.setVolume(0, at: .zero)
                    return p
                }
                let mix = AVMutableAudioMix()
                mix.inputParameters = params
                session.audioMix = mix
            }
        }

        let progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.progress = Double(session.progress)
            }
        }

        await session.export()
        progressTimer.invalidate()

        if let error = session.error { throw error }

        guard session.status == .completed else {
            throw LivePhotoError.exportFailed(session.status.rawValue)
        }
    }
}

enum LivePhotoError: LocalizedError {
    case failedToCreateImageDestination
    case failedToWriteImage
    case exportSessionCreationFailed
    case exportFailed(Int)
    case noVideoTrack
    case failedToWriteMetadata
    case contentIdentifierWriteFailed

    var errorDescription: String? {
        switch self {
        case .failedToCreateImageDestination: return "Failed to create image destination for HEIC."
        case .failedToWriteImage:             return "Failed to write cover image."
        case .exportSessionCreationFailed:    return "Failed to create export session."
        case .exportFailed(let s):            return "Export failed with status \(s)."
        case .noVideoTrack:                   return "No video track found in asset."
        case .failedToWriteMetadata:          return "Failed to write metadata."
        case .contentIdentifierWriteFailed:   return "Failed to write content identifier."
        }
    }
}
