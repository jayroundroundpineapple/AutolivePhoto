import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum GeminiVideoError: LocalizedError {
    case missingAPIKey
    case invalidEndpoint
    case imageEncodingFailed
    case apiError(Int, String)
    case missingInteractionID
    case generationFailed(String)
    case timeout
    case noVideoInResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Gemini API Key is not configured."
        case .invalidEndpoint:
            return "Invalid Gemini API endpoint URL."
        case .imageEncodingFailed:
            return "Could not encode image for Gemini API upload."
        case .apiError(let code, let message):
            return "Gemini API error (\(code)): \(message)"
        case .missingInteractionID:
            return "Gemini API did not return an interaction ID."
        case .generationFailed(let message):
            return "Gemini video generation failed: \(message)"
        case .timeout:
            return "Gemini video generation timed out."
        case .noVideoInResponse:
            return "Gemini API completed without returning video data."
        }
    }
}

/// Calls Gemini Omni 1.2 Flash via the Interactions REST API to generate a 3-second
/// realistic micro-motion video clip from a single reference image.
enum GeminiVideoService {
    private static let baseEndpoint = "https://generativelanguage.googleapis.com/v1beta/interactions"
    private static let modelName = "gemini-omni-1.2-flash"

    static func generateVideo(
        sourceImageURL: URL,
        template: ImageMotionTemplate,
        apiKey: String
    ) async throws -> URL {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiVideoError.missingAPIKey
        }

        let (base64JPEG, isPortrait) = try encodeImageForGemini(url: sourceImageURL)
        let aspectRatio = isPortrait ? "9:16" : "16:9"

        let requestBody: [String: Any] = [
            "model": modelName,
            "input": [
                [
                    "type": "image",
                    "data": base64JPEG,
                    "mime_type": "image/jpeg"
                ],
                [
                    "type": "text",
                    "text": template.aiMotionPrompt
                ]
            ],
            "response_format": [
                "type": "video",
                "duration": "3s",
                "aspect_ratio": aspectRatio,
                "resolution": "720p"
            ]
        ]

        guard let createURL = URL(string: baseEndpoint) else {
            throw GeminiVideoError.invalidEndpoint
        }

        var request = URLRequest(url: createURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: requestBody)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiVideoError.apiError(-1, "Invalid HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {
            throw GeminiVideoError.apiError(http.statusCode, extractAPIErrorMessage(from: data))
        }

        var json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        var status = (json["status"] as? String) ?? ""

        if status == "in_progress" || status == "queued" || status == "requires_continuation" {
            guard let interactionID = json["id"] as? String, !interactionID.isEmpty else {
                throw GeminiVideoError.missingInteractionID
            }
            json = try await pollInteraction(id: interactionID, apiKey: trimmedKey, session: session)
            status = (json["status"] as? String) ?? ""
        }

        if status == "failed" || status == "cancelled" {
            let errMsg = extractInteractionError(from: json) ?? "status: \(status)"
            throw GeminiVideoError.generationFailed(errMsg)
        }

        let videoData = try await extractVideoData(from: json, apiKey: trimmedKey, session: session)
        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lpm_gemini_\(UUID().uuidString)")
            .appendingPathExtension("mp4")
        try videoData.write(to: outURL)
        return outURL
    }

    // MARK: - Helpers

    private static func encodeImageForGemini(url: URL) throws -> (base64: String, isPortrait: Bool) {
        var ci = try ImageLiveRenderer.loadOrientedCIImage(from: url)
        let extent = ci.extent
        let isPortrait = extent.height > extent.width

        // Downscale large images to max long edge 1280 to keep upload crisp and lightweight.
        let longEdge = max(extent.width, extent.height)
        if longEdge > 1280 {
            let scale = 1280.0 / longEdge
            ci = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }

        let targetRect = CGRect(
            x: 0,
            y: 0,
            width: ImageLiveRenderer.evenInt(ci.extent.width),
            height: ImageLiveRenderer.evenInt(ci.extent.height)
        )
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let cg = ctx.createCGImage(ci, from: targetRect) else {
            throw GeminiVideoError.imageEncodingFailed
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw GeminiVideoError.imageEncodingFailed
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw GeminiVideoError.imageEncodingFailed
        }

        return ((mutableData as Data).base64EncodedString(), isPortrait)
    }

    private static func pollInteraction(
        id: String,
        apiKey: String,
        session: URLSession
    ) async throws -> [String: Any] {
        guard let pollURL = URL(string: "\(baseEndpoint)/\(id)") else {
            throw GeminiVideoError.invalidEndpoint
        }
        let deadline = Date().addingTimeInterval(300)
        while Date() < deadline {
            try await Task.sleep(nanoseconds: 3_000_000_000)
            var req = URLRequest(url: pollURL)
            req.httpMethod = "GET"
            req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse else { continue }
            guard (200...299).contains(http.statusCode) else {
                throw GeminiVideoError.apiError(http.statusCode, extractAPIErrorMessage(from: data))
            }
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            let status = (json["status"] as? String) ?? ""
            if status != "in_progress" && status != "queued" && status != "requires_continuation" {
                return json
            }
        }
        throw GeminiVideoError.timeout
    }

    private static func extractVideoData(
        from json: [String: Any],
        apiKey: String,
        session: URLSession
    ) async throws -> Data {
        var contentBlocks: [[String: Any]] = []
        if let outputs = json["outputs"] as? [[String: Any]] {
            contentBlocks.append(contentsOf: outputs)
        }
        if let steps = json["steps"] as? [[String: Any]] {
            for step in steps {
                if let content = step["content"] as? [[String: Any]] {
                    contentBlocks.append(contentsOf: content)
                }
            }
        }

        for block in contentBlocks {
            guard (block["type"] as? String) == "video" else { continue }
            if let b64 = block["data"] as? String,
               let decoded = Data(base64Encoded: b64) {
                return decoded
            }
            if let uriStr = block["uri"] as? String, let uri = URL(string: uriStr) {
                var req = URLRequest(url: uri)
                req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
                let (dlData, resp) = try await session.data(for: req)
                if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !dlData.isEmpty {
                    return dlData
                }
            }
        }
        throw GeminiVideoError.noVideoInResponse
    }

    private static func extractAPIErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = json["error"] as? [String: Any],
           let msg = err["message"] as? String {
            return msg
        }
        return String(data: data, encoding: .utf8)?.prefix(240).description ?? "Unknown error"
    }

    private static func extractInteractionError(from json: [String: Any]) -> String? {
        if let errors = json["errors"] as? [[String: Any]],
           let first = errors.first,
           let msg = first["message"] as? String {
            return msg
        }
        if let err = json["error"] as? [String: Any],
           let msg = err["message"] as? String {
            return msg
        }
        return nil
    }
}
