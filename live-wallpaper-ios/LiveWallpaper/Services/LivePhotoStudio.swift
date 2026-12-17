import CoreGraphics
import Foundation
import UIKit

enum LivePhotoStudioError: LocalizedError {
    case sourceMissing
    case coverUnavailable

    var errorDescription: String? {
        switch self {
        case .sourceMissing:
            return "还没选择照片，请先选一张照片。"
        case .coverUnavailable:
            return "生成的实况封面无法读取，请重试。"
        }
    }
}

/// 本机生成流水线：静态图 → 镜头动效 MOV → 封面帧 → 实况配对（JPG + MOV，同 UUID + mebx）。
/// 全程在本机完成，不上传照片，也不依赖网络。
enum LivePhotoStudio {
    static let duration: Double = 3.0
    static let fps: Int = 30
    static let outputSize = CGSize(width: 1080, height: 2340)
    static let bitrate: Int = 8_000_000

    /// - Parameter progress: 0...1 的整体进度（渲染视频占 0...0.78，封面与封装占其余）。
    static func generate(
        sourceURL: URL,
        template: ImageMotionTemplate,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> WallpaperPack {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw LivePhotoStudioError.sourceMissing
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CustomLive_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        do {
            try Task.checkCancellation()

            let renderedVideoURL = try await LocalLiveRenderer.renderLocalVideo(
                sourceURL: sourceURL,
                template: template,
                duration: duration,
                targetSize: outputSize,
                fps: fps,
                bitrate: bitrate,
                progressHandler: { rendered in
                    progress(min(0.78, max(0.0, rendered * 0.78)))
                }
            )
            defer { try? FileManager.default.removeItem(at: renderedVideoURL) }

            try Task.checkCancellation()

            let coverCG = try LocalLiveRenderer.renderCoverCGImage(
                sourceURL: sourceURL,
                template: template,
                duration: duration,
                targetSize: outputSize,
                progressOverride: template.coverFraction
            )
            progress(0.86)
            try Task.checkCancellation()

            let jpegURL = directory.appendingPathComponent("still.jpg")
            let movURL = directory.appendingPathComponent("video.mov")
            let coverOffset = duration * template.coverFraction
            let contentIdentifier = try await LivePhotoPairWriter.writePair(
                coverImage: coverCG,
                videoURL: renderedVideoURL,
                jpegURL: jpegURL,
                movURL: movURL,
                coverOffset: coverOffset
            )
            progress(0.97)

            guard let stillImage = UIImage(contentsOfFile: jpegURL.path) else {
                throw LivePhotoStudioError.coverUnavailable
            }
            progress(1.0)

            return WallpaperPack(
                sku: "custom-\(contentIdentifier)",
                title: template.displayName,
                stillURL: jpegURL,
                videoURL: movURL,
                stillImage: stillImage,
                duration: duration,
                width: Int(outputSize.width),
                height: Int(outputSize.height),
                fps: Double(fps),
                isCustom: true
            )
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
