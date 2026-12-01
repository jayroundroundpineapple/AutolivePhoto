import Foundation
import AVFoundation
import CoreGraphics
import ImageIO

struct BatchJobItem: Codable {
    var input: String
    var motion: String?
    var name: String?
    var duration: Double?
    var auto_enhance: Bool?
    var to_photos: Bool?
}

struct RenderedLiveResult: Codable {
    var input: String
    var pvt: String
    var image: String
    var mov: String
    var motion: String
    var duration: Double
    var width: Int
    var height: Int
    var imported_to_photos: Bool
}

struct CLIReport: Codable {
    var output_dir: String
    var results: [RenderedLiveResult]
}

enum AutoLiveCLIError: LocalizedError {
    case usage(String)
    case invalidInput(String)
    case invalidBatchJSON(String)

    var errorDescription: String? {
        switch self {
        case .usage(let msg): return msg
        case .invalidInput(let msg): return msg
        case .invalidBatchJSON(let msg): return msg
        }
    }
}

@main
struct AutoLiveCLI {
    static func parseArgs() throws -> (
        input: String?,
        batchJSON: String?,
        motion: String,
        duration: Double,
        preset: String,
        autoEnhance: Bool,
        outputDir: String,
        name: String?,
        toPhotos: Bool
    ) {
        let args = Array(CommandLine.arguments.dropFirst())
        var input: String?
        var batchJSON: String?
        var motion = "handheld"
        var duration = 2.5
        var preset = "xiaohongshu"
        var autoEnhance = false
        var outputDir = FileManager.default.currentDirectoryPath + "/output"
        var name: String?
        var toPhotos = false

        var i = 0
        while i < args.count {
            let flag = args[i]
            switch flag {
            case "--input", "-i":
                i += 1; guard i < args.count else { throw AutoLiveCLIError.usage("Missing value for \(flag)") }
                input = args[i]
            case "--batch-json":
                i += 1; guard i < args.count else { throw AutoLiveCLIError.usage("Missing value for \(flag)") }
                batchJSON = args[i]
            case "--motion", "-m":
                i += 1; guard i < args.count else { throw AutoLiveCLIError.usage("Missing value for \(flag)") }
                motion = args[i]
            case "--duration", "-d":
                i += 1; guard i < args.count, let v = Double(args[i]) else { throw AutoLiveCLIError.usage("Invalid value for \(flag)") }
                duration = v
            case "--preset":
                i += 1; guard i < args.count else { throw AutoLiveCLIError.usage("Missing value for \(flag)") }
                preset = args[i]
            case "--auto-enhance":
                autoEnhance = true
            case "--output-dir", "-o":
                i += 1; guard i < args.count else { throw AutoLiveCLIError.usage("Missing value for \(flag)") }
                outputDir = args[i]
            case "--name", "-n":
                i += 1; guard i < args.count else { throw AutoLiveCLIError.usage("Missing value for \(flag)") }
                name = args[i]
            case "--to-photos":
                toPhotos = true
            case "--help", "-h":
                throw AutoLiveCLIError.usage(
                    "Usage: autolive_cli (--input IMG | --batch-json FILE) [--motion handheld|focus_pull|steaming|zoom_in|sunlight|dolly_hold] [--duration 2.5] [--preset xiaohongshu|douyin|custom] [--auto-enhance] [--output-dir DIR] [--name NAME] [--to-photos]"
                )
            default:
                throw AutoLiveCLIError.usage("Unknown argument: \(flag)")
            }
            i += 1
        }

        if input == nil && batchJSON == nil {
            throw AutoLiveCLIError.usage("Either --input or --batch-json is required.")
        }
        return (input, batchJSON, motion, duration, preset, autoEnhance, outputDir, name, toPhotos)
    }

    static func resolveSettings(_ presetName: String) -> ExportSettings {
        switch presetName.lowercased() {
        case "xiaohongshu", "xhs":
            return PlatformPreset.xiaohongshu.recommended
        case "douyin":
            return PlatformPreset.douyin.recommended
        default:
            return ExportSettings(codec: .h264, resolution: .p1080, quality: .high, frameRate: .fps30, exportHDR: false, muteAudio: true)
        }
    }

    static func imagePixelSize(_ url: URL) -> (Int, Int) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            return (0, 0)
        }
        return ((props[kCGImagePropertyPixelWidth] as? Int) ?? 0,
                (props[kCGImagePropertyPixelHeight] as? Int) ?? 0)
    }

    static func run() async throws {
        let opts = try parseArgs()
        let outDirURL = URL(fileURLWithPath: (opts.outputDir as NSString).expandingTildeInPath)
        try FileManager.default.createDirectory(at: outDirURL, withIntermediateDirectories: true)

        var jobs: [BatchJobItem] = []
        if let batchPath = opts.batchJSON {
            let expanded = (batchPath as NSString).expandingTildeInPath
            let data = try Data(contentsOf: URL(fileURLWithPath: expanded))
            jobs = try JSONDecoder().decode([BatchJobItem].self, from: data)
        } else if let inputPath = opts.input {
            jobs = [BatchJobItem(
                input: inputPath,
                motion: opts.motion,
                name: opts.name,
                duration: opts.duration,
                auto_enhance: opts.autoEnhance,
                to_photos: opts.toPhotos
            )]
        }

        let settings = resolveSettings(opts.preset)
        let creator = LivePhotoCreator()
        var results: [RenderedLiveResult] = []

        for (idx, job) in jobs.enumerated() {
            let expandedInput = (job.input as NSString).expandingTildeInPath
            let srcURL = URL(fileURLWithPath: expandedInput)
            guard FileManager.default.fileExists(atPath: srcURL.path) else {
                throw AutoLiveCLIError.invalidInput("Input image not found: \(srcURL.path)")
            }

            let tpl = ImageMotionTemplate(rawValue: job.motion ?? opts.motion) ?? .handheldLive
            let dur = min(max(job.duration ?? opts.duration, 1.0), 4.0)
            let enhance = job.auto_enhance ?? opts.autoEnhance
            let importPhotos = job.to_photos ?? opts.toPhotos

            var autoParams: [(name: String, params: [String: Any])] = []
            if enhance {
                let rawCover = try ImageLiveRenderer.renderCoverCGImage(
                    sourceURL: srcURL,
                    template: tpl,
                    duration: dur,
                    settings: settings,
                    colorGrade: .identity,
                    autoFilterParams: []
                )
                autoParams = ColorGrade.computeAutoFilterParams(from: rawCover)
            }

            let tempMov = try await ImageLiveRenderer.renderLocalVideo(
                sourceURL: srcURL,
                template: tpl,
                duration: dur,
                settings: settings,
                colorGrade: .identity,
                autoFilterParams: autoParams
            )
            let coverCG = try ImageLiveRenderer.renderCoverCGImage(
                sourceURL: srcURL,
                template: tpl,
                duration: dur,
                settings: settings,
                colorGrade: .identity,
                autoFilterParams: autoParams
            )

            let stem = srcURL.deletingPathExtension().lastPathComponent
            let baseName = job.name ?? "\(stem)_\(tpl.slug)_\(String(format: "%02d", idx + 1))"
            let coverOffset = dur * tpl.coverFraction

            let bundle = try await creator.createPVTPackage(
                coverImage: coverCG,
                videoURL: tempMov,
                outputDirectory: outDirURL,
                coverOffset: coverOffset,
                baseName: baseName
            )
            try? FileManager.default.removeItem(at: tempMov)

            if importPhotos {
                try await creator.importToPhotos(imageURL: bundle.imageURL, videoURL: bundle.videoURL)
            }

            let (w, h) = imagePixelSize(bundle.imageURL)
            results.append(RenderedLiveResult(
                input: srcURL.path,
                pvt: bundle.pvtURL.path,
                image: bundle.imageURL.path,
                mov: bundle.videoURL.path,
                motion: tpl.rawValue,
                duration: dur,
                width: w,
                height: h,
                imported_to_photos: importPhotos
            ))
        }

        let report = CLIReport(output_dir: outDirURL.path, results: results)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let outData = try encoder.encode(report)
        if let jsonStr = String(data: outData, encoding: .utf8) {
            print(jsonStr)
        }
    }

    static func main() async {
        do {
            try await run()
        } catch {
            fputs("error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
