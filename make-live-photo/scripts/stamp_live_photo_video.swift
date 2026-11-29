#!/usr/bin/env swift

import AVFoundation
import CoreMedia
import Foundation

enum LivePhotoVideoError: LocalizedError {
    case invalidArguments
    case missingVideoTrack
    case cannotAdd(String)
    case cannotStart(String)
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidArguments:
            return "Usage: stamp_live_photo_video.swift INPUT.mov OUTPUT.mov CONTENT_IDENTIFIER"
        case .missingVideoTrack:
            return "Input MOV does not contain a video track."
        case .cannotAdd(let detail), .cannotStart(let detail), .writeFailed(let detail):
            return detail
        }
    }
}

func metadataItem(
    identifier: AVMetadataIdentifier,
    value: NSObject & NSCopying,
    dataType: String
) -> AVMetadataItem {
    let item = AVMutableMetadataItem()
    item.identifier = identifier
    item.value = value
    item.dataType = dataType
    return item.copy() as! AVMetadataItem
}

func copySamples(
    from readerOutput: AVAssetReaderTrackOutput,
    to writerInput: AVAssetWriterInput,
    writer: AVAssetWriter
) throws {
    while let sampleBuffer = readerOutput.copyNextSampleBuffer() {
        while !writerInput.isReadyForMoreMediaData {
            if writer.status == .failed || writer.status == .cancelled {
                throw LivePhotoVideoError.writeFailed(
                    writer.error?.localizedDescription ?? "Asset writer stopped accepting data."
                )
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard writerInput.append(sampleBuffer) else {
            throw LivePhotoVideoError.writeFailed(
                writer.error?.localizedDescription ?? "Could not append media sample."
            )
        }
    }
    writerInput.markAsFinished()
}

func copyTracks(
    _ tracks: [(AVAssetReaderTrackOutput, AVAssetWriterInput)],
    writer: AVAssetWriter
) throws {
    let group = DispatchGroup()
    let errorLock = NSLock()
    var copyError: Error?

    for (index, track) in tracks.enumerated() {
        group.enter()
        DispatchQueue(label: "live-photo.track-copy.\(index)").async {
            defer { group.leave() }
            do {
                try copySamples(from: track.0, to: track.1, writer: writer)
            } catch {
                errorLock.lock()
                if copyError == nil {
                    copyError = error
                }
                errorLock.unlock()
            }
        }
    }
    group.wait()
    if let copyError {
        throw copyError
    }
}

func copyVideoWithLivePhotoMetadata(inputURL: URL, outputURL: URL, identifier: String) throws {
    let asset = AVURLAsset(url: inputURL)
    guard let videoTrack = asset.tracks(withMediaType: .video).first else {
        throw LivePhotoVideoError.missingVideoTrack
    }
    let audioTrack = asset.tracks(withMediaType: .audio).first

    let reader = try AVAssetReader(asset: asset)
    let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
    guard reader.canAdd(readerOutput) else {
        throw LivePhotoVideoError.cannotAdd("Could not read the video track.")
    }
    reader.add(readerOutput)
    var audioReaderOutput: AVAssetReaderTrackOutput?
    if let audioTrack {
        let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
        guard reader.canAdd(output) else {
            throw LivePhotoVideoError.cannotAdd("Could not read the audio track.")
        }
        reader.add(output)
        audioReaderOutput = output
    }

    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
    writer.metadata = [
        metadataItem(
            identifier: .quickTimeMetadataContentIdentifier,
            value: identifier as NSString,
            dataType: kCMMetadataBaseDataType_UTF8 as String
        )
    ]

    let formatDescription = videoTrack.formatDescriptions.first as! CMFormatDescription
    let writerInput = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: nil,
        sourceFormatHint: formatDescription
    )
    writerInput.expectsMediaDataInRealTime = false
    guard writer.canAdd(writerInput) else {
        throw LivePhotoVideoError.cannotAdd("Could not add the output video track.")
    }
    writer.add(writerInput)
    var audioWriterInput: AVAssetWriterInput?
    if let audioTrack {
        let audioFormatDescription = audioTrack.formatDescriptions.first as! CMFormatDescription
        let input = AVAssetWriterInput(
            mediaType: .audio,
            outputSettings: nil,
            sourceFormatHint: audioFormatDescription
        )
        input.expectsMediaDataInRealTime = false
        guard writer.canAdd(input) else {
            throw LivePhotoVideoError.cannotAdd("Could not add the output audio track.")
        }
        writer.add(input)
        audioWriterInput = input
    }

    let metadataSpecifications: [[String: Any]] = [[
        kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
            "mdta/com.apple.quicktime.still-image-time",
        kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
            kCMMetadataBaseDataType_SInt8 as String,
    ]]
    var metadataFormatDescription: CMFormatDescription?
    let metadataFormatStatus = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
        allocator: kCFAllocatorDefault,
        metadataType: kCMMetadataFormatType_Boxed,
        metadataSpecifications: metadataSpecifications as CFArray,
        formatDescriptionOut: &metadataFormatDescription
    )
    guard metadataFormatStatus == 0, let metadataFormatDescription else {
        throw LivePhotoVideoError.cannotAdd("Could not describe the Live Photo metadata format.")
    }
    let metadataInput = AVAssetWriterInput(
        mediaType: .metadata,
        outputSettings: nil,
        sourceFormatHint: metadataFormatDescription
    )
    metadataInput.expectsMediaDataInRealTime = false
    guard writer.canAdd(metadataInput) else {
        throw LivePhotoVideoError.cannotAdd("Could not add the Live Photo metadata track.")
    }
    writer.add(metadataInput)
    let metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)

    guard reader.startReading() else {
        throw LivePhotoVideoError.cannotStart("Could not start reading: \(reader.error?.localizedDescription ?? "unknown error")")
    }
    guard writer.startWriting() else {
        throw LivePhotoVideoError.cannotStart("Could not start writing: \(writer.error?.localizedDescription ?? "unknown error")")
    }
    writer.startSession(atSourceTime: .zero)

    let stillImageTime = metadataItem(
        identifier: AVMetadataIdentifier(rawValue: "mdta/com.apple.quicktime.still-image-time"),
        value: NSNumber(value: 0),
        dataType: kCMMetadataBaseDataType_SInt8 as String
    )
    let metadataGroup = AVTimedMetadataGroup(
        items: [stillImageTime],
        timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 600))
    )
    guard metadataAdaptor.append(metadataGroup) else {
        throw LivePhotoVideoError.writeFailed("Could not write the still-image-time metadata.")
    }
    metadataInput.markAsFinished()

    var tracksToCopy = [(readerOutput, writerInput)]
    if let audioReaderOutput, let audioWriterInput {
        tracksToCopy.append((audioReaderOutput, audioWriterInput))
    }
    try copyTracks(tracksToCopy, writer: writer)

    if reader.status == .failed {
        throw LivePhotoVideoError.writeFailed(reader.error?.localizedDescription ?? "Could not finish reading video.")
    }

    let completion = DispatchSemaphore(value: 0)
    writer.finishWriting {
        completion.signal()
    }
    completion.wait()

    guard writer.status == .completed else {
        throw LivePhotoVideoError.writeFailed(writer.error?.localizedDescription ?? "Could not finish writing the MOV.")
    }
}

do {
    guard CommandLine.arguments.count == 4 else {
        throw LivePhotoVideoError.invalidArguments
    }
    try copyVideoWithLivePhotoMetadata(
        inputURL: URL(fileURLWithPath: CommandLine.arguments[1]),
        outputURL: URL(fileURLWithPath: CommandLine.arguments[2]),
        identifier: CommandLine.arguments[3]
    )
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
