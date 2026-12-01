import AVFoundation
import CoreGraphics
import Photos
import UniformTypeIdentifiers

class LivePhotoCreator {

    /// Creates a Live Photo pair by stamping both the image and video with the same content identifier UUID.
    /// - Parameter coverOffset: Time (in seconds) of the cover frame within the *exported* (trimmed) video,
    ///   i.e. `coverTime - startTime`. Photos.app uses this to offer "Make Key Photo" and to sync
    ///   the still image with the correct video frame. When it is -1 Photos cannot locate the key
    ///   frame and disables the "Make Key Photo" option.
    func createLivePhoto(
        coverImage: CGImage,
        videoURL: URL,
        outputDirectory: URL,
        coverOffset: Double = 0,
        baseName: String? = nil
    ) async throws -> (imageURL: URL, videoURL: URL) {
        let uuid = UUID().uuidString
        let filePrefix: String
        if let raw = baseName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            filePrefix = raw.replacingOccurrences(of: "/", with: "_")
        } else {
            filePrefix = "IMG_\(uuid)"
        }

        // Write the cover image as HEIC with the content identifier
        let imageURL = outputDirectory.appendingPathComponent("\(filePrefix).heic")
        try? FileManager.default.removeItem(at: imageURL)
        try writeImageWithContentIdentifier(cgImage: coverImage, uuid: uuid, to: imageURL)

        // Write the video with the content identifier + still-image-time
        let pairedVideoURL = outputDirectory.appendingPathComponent("\(filePrefix).mov")
        try? FileManager.default.removeItem(at: pairedVideoURL)
        try await writeVideoWithContentIdentifier(
            sourceURL: videoURL, uuid: uuid, coverOffset: coverOffset, to: pairedVideoURL)

        return (imageURL: imageURL, videoURL: pairedVideoURL)
    }

    /// Writes a CGImage as HEIC with the Apple Content Identifier in MakerApple dictionary (key 17).
    private func writeImageWithContentIdentifier(cgImage: CGImage, uuid: String, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.heic.identifier as CFString,
            1,
            nil
        ) else {
            throw LivePhotoError.failedToCreateImageDestination
        }

        // The content identifier goes into the MakerApple dictionary at key 17.
        // This is what Apple uses to pair a still image with its Live Photo video.
        let makerAppleDict: [String: Any] = [
            "17": uuid
        ]

        let properties: [CFString: Any] = [
            kCGImagePropertyMakerAppleDictionary: makerAppleDict,
            // CRITICAL for HDR: prevent CGImageDestination from converting the
            // wide-color / HLG CGImage to sRGB when writing HEIC.
            // With this false, the original CGColorSpace (e.g. ITU_R_2100_HLG) is preserved.
            kCGImageDestinationOptimizeColorForSharing: false
        ]

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)

        if !CGImageDestinationFinalize(destination) {
            throw LivePhotoError.failedToWriteImage
        }
    }

    /// Writes the video MOV file with the QuickTime content identifier and a
    /// standard boxed timed-metadata track (`mebx` / `mdta/com.apple.quicktime.still-image-time`)
    /// required by iOS Photos (including AirDrop from macOS Photos to iPhone).
    /// - Parameter coverOffset: Seconds from the start of the *trimmed* video where the cover frame is.
    private func writeVideoWithContentIdentifier(
        sourceURL: URL,
        uuid: String,
        coverOffset: Double,
        to outputURL: URL
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: sourceURL)
            guard let videoTrack = asset.tracks(withMediaType: .video).first else {
                throw LivePhotoError.failedToWriteMetadata
            }
            let audioTrack = asset.tracks(withMediaType: .audio).first

            let reader = try AVAssetReader(asset: asset)
            let videoReaderOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
            guard reader.canAdd(videoReaderOutput) else {
                throw LivePhotoError.failedToWriteMetadata
            }
            reader.add(videoReaderOutput)

            var audioReaderOutput: AVAssetReaderTrackOutput?
            if let audioTrack {
                let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
                if reader.canAdd(output) {
                    reader.add(output)
                    audioReaderOutput = output
                }
            }

            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

            // ── 1. Movie-level Content Identifier ──────────────────────────────
            let idItem = AVMutableMetadataItem()
            idItem.identifier = .quickTimeMetadataContentIdentifier
            idItem.value = uuid as NSString
            idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
            writer.metadata = [idItem.copy() as! AVMetadataItem]

            // ── 2. Video track (passthrough) ───────────────────────────────────
            guard let videoFormatDesc = videoTrack.formatDescriptions.first else {
                throw LivePhotoError.failedToWriteMetadata
            }
            let videoWriterInput = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: nil,
                sourceFormatHint: (videoFormatDesc as! CMFormatDescription)
            )
            videoWriterInput.expectsMediaDataInRealTime = false
            videoWriterInput.transform = videoTrack.preferredTransform
            guard writer.canAdd(videoWriterInput) else {
                throw LivePhotoError.failedToWriteMetadata
            }
            writer.add(videoWriterInput)

            // ── 3. Audio track (passthrough, if present) ───────────────────────
            var audioWriterInput: AVAssetWriterInput?
            if let audioTrack, let audioFormatDesc = audioTrack.formatDescriptions.first, audioReaderOutput != nil {
                let input = AVAssetWriterInput(
                    mediaType: .audio,
                    outputSettings: nil,
                    sourceFormatHint: (audioFormatDesc as! CMFormatDescription)
                )
                input.expectsMediaDataInRealTime = false
                if writer.canAdd(input) {
                    writer.add(input)
                    audioWriterInput = input
                }
            }

            // ── 4. Timed Metadata Track (`mebx`: still-image-time) ─────────────
            // iOS Photos requires a boxed timed metadata track (SInt8 = 0) at the
            // cover frame timestamp; movie-level float32 metadata alone is ignored
            // by iOS when AirDropping from macOS Photos.
            let metadataSpecs: [[String: Any]] = [[
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                    "mdta/com.apple.quicktime.still-image-time",
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                    kCMMetadataBaseDataType_SInt8 as String,
            ]]
            var metadataFormatDesc: CMFormatDescription?
            let fmtStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
                allocator: kCFAllocatorDefault,
                metadataType: kCMMetadataFormatType_Boxed,
                metadataSpecifications: metadataSpecs as CFArray,
                formatDescriptionOut: &metadataFormatDesc
            )
            guard fmtStatus == 0, let metadataFormatDesc else {
                throw LivePhotoError.failedToWriteMetadata
            }
            let metadataInput = AVAssetWriterInput(
                mediaType: .metadata,
                outputSettings: nil,
                sourceFormatHint: metadataFormatDesc
            )
            metadataInput.expectsMediaDataInRealTime = false
            guard writer.canAdd(metadataInput) else {
                throw LivePhotoError.failedToWriteMetadata
            }
            writer.add(metadataInput)
            let metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)

            guard reader.startReading(), writer.startWriting() else {
                throw LivePhotoError.contentIdentifierWriteFailed
            }
            writer.startSession(atSourceTime: .zero)

            let durationSec = CMTimeGetSeconds(asset.duration)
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
                throw LivePhotoError.contentIdentifierWriteFailed
            }
            metadataInput.markAsFinished()

            // Copy media samples concurrently across tracks
            var trackPairs: [(AVAssetReaderTrackOutput, AVAssetWriterInput)] = [(videoReaderOutput, videoWriterInput)]
            if let aOut = audioReaderOutput, let aIn = audioWriterInput {
                trackPairs.append((aOut, aIn))
            }

            let dispatchGroup = DispatchGroup()
            let errLock = NSLock()
            var copyError: Error?

            for (idx, pair) in trackPairs.enumerated() {
                dispatchGroup.enter()
                DispatchQueue(label: "livephoto.copy.\(idx)").async {
                    defer { dispatchGroup.leave() }
                    let (rOut, wIn) = pair
                    while let sample = rOut.copyNextSampleBuffer() {
                        while !wIn.isReadyForMoreMediaData {
                            if writer.status == .failed || writer.status == .cancelled {
                                errLock.lock()
                                if copyError == nil { copyError = writer.error ?? LivePhotoError.contentIdentifierWriteFailed }
                                errLock.unlock()
                                return
                            }
                            Thread.sleep(forTimeInterval: 0.005)
                        }
                        if !wIn.append(sample) {
                            errLock.lock()
                            if copyError == nil { copyError = writer.error ?? LivePhotoError.contentIdentifierWriteFailed }
                            errLock.unlock()
                            return
                        }
                    }
                    wIn.markAsFinished()
                }
            }
            dispatchGroup.wait()

            if let copyError { throw copyError }
            if reader.status == .failed {
                throw reader.error ?? LivePhotoError.contentIdentifierWriteFailed
            }

            await writer.finishWriting()
            if let error = writer.error { throw error }
            guard writer.status == .completed else {
                throw LivePhotoError.contentIdentifierWriteFailed
            }
        }.value
    }

    /// Import the Live Photo pair into Photos.app using PHPhotoLibrary.
    func importToPhotos(imageURL: URL, videoURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized else {
            throw LivePhotoError.failedToWriteMetadata
        }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false

            request.addResource(with: .photo, fileURL: imageURL, options: options)
            request.addResource(with: .pairedVideo, fileURL: videoURL, options: options)
        }
    }
}
