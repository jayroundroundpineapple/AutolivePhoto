import AVFoundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum LivePhotoPairError: LocalizedError {
    case invalidVideo
    case failedToCreateImageDestination
    case failedToWriteImage
    case failedToWriteMetadata
    case contentIdentifierWriteFailed
    case readerOrWriterFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidVideo:
            return "生成的视频缺少可读取的画面轨道。"
        case .failedToCreateImageDestination:
            return "无法创建封面图写入目标。"
        case .failedToWriteImage:
            return "无法写入实况封面图。"
        case .failedToWriteMetadata:
            return "无法写入实况元数据。"
        case .contentIdentifierWriteFailed:
            return "无法写入实况内容标识或关键帧时间轨。"
        case .readerOrWriterFailed(let detail):
            return "封装实况视频失败：\(detail)"
        }
    }
}

/// 把封面图 + 渲染好的 MOV 封装成 iOS 相册认可的实况配对（同 UUID + `mebx` 关键帧时间轨）。
/// 逻辑与 macOS 版 `LivePhotoCreator.createLivePhotoPair` 一致，去掉音频轨并改用 async API。
enum LivePhotoPairWriter {

    /// - Parameter coverOffset: 封面帧在视频中的秒数（`duration * coverFraction`）。
    /// - Returns: 写入 JPG / MOV 的共享内容标识（大写 UUID 字符串）。
    @discardableResult
    static func writePair(
        coverImage: CGImage,
        videoURL: URL,
        jpegURL: URL,
        movURL: URL,
        coverOffset: Double
    ) async throws -> String {
        let uuid = UUID().uuidString.uppercased()

        try? FileManager.default.removeItem(at: jpegURL)
        try writeJPEGWithContentIdentifier(cgImage: coverImage, uuid: uuid, to: jpegURL)

        try? FileManager.default.removeItem(at: movURL)
        try await writeVideoWithContentIdentifier(
            sourceURL: videoURL,
            uuid: uuid,
            coverOffset: coverOffset,
            to: movURL
        )
        return uuid
    }

    // MARK: - Still image (JPEG + MakerApple 17)

    private static func writeJPEGWithContentIdentifier(
        cgImage: CGImage,
        uuid: String,
        to url: URL
    ) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw LivePhotoPairError.failedToCreateImageDestination
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let nowStr = formatter.string(from: Date())

        let makerAppleDict: [String: Any] = ["17": uuid]
        let exifDict: [CFString: Any] = [
            kCGImagePropertyExifDateTimeOriginal: nowStr,
            kCGImagePropertyExifDateTimeDigitized: nowStr
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyMakerAppleDictionary: makerAppleDict,
            kCGImagePropertyExifDictionary: exifDict,
            kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImageDestinationOptimizeColorForSharing: false
        ]

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw LivePhotoPairError.failedToWriteImage
        }
    }

    // MARK: - Video (QuickTime content identifier + mebx timed metadata track)

    private static func writeVideoWithContentIdentifier(
        sourceURL: URL,
        uuid: String,
        coverOffset: Double,
        to outputURL: URL
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: sourceURL)
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let videoTrack = videoTracks.first else {
                throw LivePhotoPairError.invalidVideo
            }
            let assetDuration = try await asset.load(.duration)
            let formatDescs = try await videoTrack.load(.formatDescriptions)
            let preferredTransform = try await videoTrack.load(.preferredTransform)

            guard let videoFormatDesc = formatDescs.first,
                  let formatDescription = videoFormatDesc as? CMFormatDescription else {
                throw LivePhotoPairError.failedToWriteMetadata
            }

            let reader = try AVAssetReader(asset: asset)
            let videoReaderOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
            guard reader.canAdd(videoReaderOutput) else {
                throw LivePhotoPairError.failedToWriteMetadata
            }
            reader.add(videoReaderOutput)

            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

            // 1) 电影级 Content Identifier
            let idItem = AVMutableMetadataItem()
            idItem.identifier = .quickTimeMetadataContentIdentifier
            idItem.value = uuid as NSString
            idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
            writer.metadata = [idItem.copy() as! AVMetadataItem]

            // 2) 视频轨（passthrough，不二次编码）
            let videoWriterInput = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: nil,
                sourceFormatHint: formatDescription
            )
            videoWriterInput.expectsMediaDataInRealTime = false
            videoWriterInput.transform = preferredTransform
            guard writer.canAdd(videoWriterInput) else {
                throw LivePhotoPairError.failedToWriteMetadata
            }
            writer.add(videoWriterInput)

            // 3) 关键帧时间轨（`mebx`：mdta/com.apple.quicktime.still-image-time，SInt8 = 0）
            let metadataSpecs: [[String: Any]] = [[
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                    "mdta/com.apple.quicktime.still-image-time",
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                    kCMMetadataBaseDataType_SInt8 as String
            ]]
            var metadataFormatDesc: CMFormatDescription?
            let fmtStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
                allocator: kCFAllocatorDefault,
                metadataType: kCMMetadataFormatType_Boxed,
                metadataSpecifications: metadataSpecs as CFArray,
                formatDescriptionOut: &metadataFormatDesc
            )
            guard fmtStatus == 0, let metadataFormatDesc else {
                throw LivePhotoPairError.failedToWriteMetadata
            }
            let metadataInput = AVAssetWriterInput(
                mediaType: .metadata,
                outputSettings: nil,
                sourceFormatHint: metadataFormatDesc
            )
            metadataInput.expectsMediaDataInRealTime = false
            guard writer.canAdd(metadataInput) else {
                throw LivePhotoPairError.failedToWriteMetadata
            }
            writer.add(metadataInput)
            let metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)

            guard reader.startReading(), writer.startWriting() else {
                throw LivePhotoPairError.readerOrWriterFailed(
                    writer.error?.localizedDescription ?? "reader/writer failed to start"
                )
            }
            writer.startSession(atSourceTime: .zero)

            let durationSec = CMTimeGetSeconds(assetDuration)
            let safeOffset = durationSec.isFinite && durationSec > 0.05
                ? min(max(0.0, coverOffset), durationSec - 0.05)
                : max(0.0, coverOffset)
            let stillTime = CMTime(seconds: safeOffset, preferredTimescale: 600)

            let stillItem = AVMutableMetadataItem()
            stillItem.identifier = AVMetadataIdentifier(rawValue: "mdta/com.apple.quicktime.still-image-time")
            stillItem.value = NSNumber(value: Int8(0))
            stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String

            let group = AVTimedMetadataGroup(
                items: [stillItem.copy() as! AVMetadataItem],
                timeRange: CMTimeRange(start: stillTime, duration: CMTime(value: 1, timescale: 600))
            )
            guard metadataAdaptor.append(group) else {
                throw LivePhotoPairError.contentIdentifierWriteFailed
            }
            metadataInput.markAsFinished()

            // 4) 顺序拷贝视频样本
            while let sample = videoReaderOutput.copyNextSampleBuffer() {
                while !videoWriterInput.isReadyForMoreMediaData {
                    if writer.status == .failed || writer.status == .cancelled {
                        throw LivePhotoPairError.readerOrWriterFailed(
                            writer.error?.localizedDescription ?? "Writer aborted"
                        )
                    }
                    try await Task.sleep(nanoseconds: 5_000_000)
                }
                if !videoWriterInput.append(sample) {
                    throw LivePhotoPairError.readerOrWriterFailed(
                        writer.error?.localizedDescription ?? "Failed to append video sample"
                    )
                }
            }
            videoWriterInput.markAsFinished()

            if reader.status == .failed {
                throw LivePhotoPairError.readerOrWriterFailed(
                    reader.error?.localizedDescription ?? "Reader failed"
                )
            }

            await writer.finishWriting()
            if let error = writer.error {
                throw LivePhotoPairError.readerOrWriterFailed(error.localizedDescription)
            }
            guard writer.status == .completed else {
                throw LivePhotoPairError.contentIdentifierWriteFailed
            }
        }.value
    }
}
