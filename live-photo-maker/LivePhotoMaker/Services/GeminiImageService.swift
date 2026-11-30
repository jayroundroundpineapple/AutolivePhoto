import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

enum GeminiImageError: LocalizedError {
    case missingAPIKey
    case invalidEndpoint
    case imageEncodingFailed
    case missingReferenceImage
    case apiError(Int, String)
    case noImageReturned
    case invalidAnalysisJSON

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Gemini API Key is not configured. Open API Key Settings first."
        case .invalidEndpoint:
            return "Invalid Gemini Interactions endpoint URL."
        case .imageEncodingFailed:
            return "Failed to encode reference image."
        case .missingReferenceImage:
            return "Selected template has no valid reference image."
        case .apiError(let code, let message):
            return "Gemini Image API error (\(code)): \(message)"
        case .noImageReturned:
            return "Gemini completed without returning an image."
        case .invalidAnalysisJSON:
            return "Could not parse analyzed template structure from Gemini."
        }
    }
}

struct AnalyzedTemplateDraft: Codable {
    var suggestedName: String
    var sceneTag: String
    var lockedElements: String
    var variableRules: String
    var containerRule: String
    var allowMultiContainer: Bool
    var minContainers: Int
    var maxContainers: Int
    var preferredMotionTemplate: String
}

/// Handles Gemini Interactions API calls for:
/// 1) Reference-guided image generation (`gemini-nano-banana-2.1` / `gemini-3-pro-image`)
/// 2) Multimodal photo-to-template rule extraction (`gemini-4-hydrogen`)
enum GeminiImageService {
    private static let endpoint = "https://generativelanguage.googleapis.com/v1beta/interactions"
    private static let apiRevision = "2026-05-20"
    static let defaultImageModel = "gemini-nano-banana-2.1"
    private static let analysisModel = "gemini-4-hydrogen"

    // MARK: - Reference-guided image generation

    static func generateImageFromTemplate(
        template: SceneTemplate,
        referenceURLs: [URL],
        requestedSubject: String,
        apiKey: String,
        model: String = defaultImageModel
    ) async throws -> URL {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiImageError.missingAPIKey
        }
        guard !referenceURLs.isEmpty else {
            throw GeminiImageError.missingReferenceImage
        }

        let prompt = template.buildImagePrompt(requestedSubject: requestedSubject)
        var inputParts: [[String: Any]] = [
            ["type": "text", "text": prompt]
        ]

        for refURL in referenceURLs.prefix(4) {
            let encoded = try encodeImageAsJPEG(url: refURL, maxLongEdge: 1536)
            inputParts.append([
                "type": "image",
                "data": encoded.base64,
                "mime_type": "image/jpeg"
            ])
        }

        let ratio = normalizeAspectRatio(template.aspectRatio, fallbackSize: nil)
        let body: [String: Any] = [
            "model": model,
            "input": inputParts,
            "response_format": [
                "type": "image",
                "aspect_ratio": ratio,
                "image_size": "1K"
            ],
            "store": false
        ]

        let json = try await postInteraction(body: body, apiKey: trimmedKey, timeout: 180)
        let (imageData, ext) = try extractImageData(from: json)

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("lpm_gen_\(UUID().uuidString)")
            .appendingPathExtension(ext)
        try imageData.write(to: outURL)
        return outURL
    }

    // MARK: - Photo-to-template multimodal rule analysis

    static func analyzePhotoToTemplateDraft(
        imageURL: URL,
        categoryHint: String,
        apiKey: String
    ) async throws -> AnalyzedTemplateDraft {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiImageError.missingAPIKey
        }

        let encoded = try encodeImageAsJPEG(url: imageURL, maxLongEdge: 1280)
        let prompt = """
        Analyze this photo so it can be reused as a template for generating realistic daily smartphone check-in photos (category: \(categoryHint)).
        Identify:
        1. Which background elements, surfaces, trays/desks/props, camera angle, and lighting must stay LOCKED.
        2. Which main subject elements (dishes, food items, outfit, pose, minor bowl/chopstick positions) can VARY.
        3. Container/vessel count flexibility (for example: whether the number of bowls/pots can vary between 1 and 2, or must stay fixed).
        4. Choose the best matching Live Photo motion template from: handheld, focus_pull, steaming, zoom_in, sunlight, dolly_hold.
        Keep suggestedName (2-8 Chinese characters) and sceneTag (2-4 Chinese characters) concise and natural.
        Write lockedElements, variableRules, and containerRule in clear English for image-editing models.
        """

        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "suggestedName": ["type": "string"],
                "sceneTag": ["type": "string"],
                "lockedElements": ["type": "string"],
                "variableRules": ["type": "string"],
                "containerRule": ["type": "string"],
                "allowMultiContainer": ["type": "boolean"],
                "minContainers": ["type": "integer"],
                "maxContainers": ["type": "integer"],
                "preferredMotionTemplate": [
                    "type": "string",
                    "enum": ["handheld", "focus_pull", "steaming", "zoom_in", "sunlight", "dolly_hold"]
                ]
            ],
            "required": [
                "suggestedName", "sceneTag", "lockedElements", "variableRules",
                "containerRule", "allowMultiContainer", "minContainers", "maxContainers",
                "preferredMotionTemplate"
            ]
        ]

        let body: [String: Any] = [
            "model": analysisModel,
            "input": [
                [
                    "type": "image",
                    "data": encoded.base64,
                    "mime_type": "image/jpeg"
                ],
                [
                    "type": "text",
                    "text": prompt
                ]
            ],
            "response_format": [
                "type": "text",
                "mime_type": "application/json",
                "schema": schema
            ],
            "store": false
        ]

        let json = try await postInteraction(body: body, apiKey: trimmedKey, timeout: 90)
        guard let text = extractTextResponse(from: json),
              let data = text.data(using: .utf8),
              let draft = try? JSONDecoder().decode(AnalyzedTemplateDraft.self, from: data) else {
            throw GeminiImageError.invalidAnalysisJSON
        }
        return draft
    }

    // MARK: - Aspect ratio & image encoding helpers

    static func inferAspectRatioString(from url: URL) -> String {
        guard let ci = try? ImageLiveRenderer.loadOrientedCIImage(from: url) else {
            return "3:4"
        }
        return normalizeAspectRatio(nil, fallbackSize: ci.extent.size)
    }

    static func normalizeAspectRatio(_ raw: String?, fallbackSize: CGSize?) -> String {
        let supported = ["1:1", "2:3", "3:2", "3:4", "4:3", "4:5", "5:4", "9:16", "16:9"]
        if let raw, supported.contains(raw) {
            return raw
        }
        guard let size = fallbackSize, size.width > 0, size.height > 0 else {
            return "3:4"
        }
        let ratio = Double(size.width / size.height)
        let candidates: [(String, Double)] = [
            ("1:1", 1.0),
            ("2:3", 2.0 / 3.0),
            ("3:2", 3.0 / 2.0),
            ("3:4", 3.0 / 4.0),
            ("4:3", 4.0 / 3.0),
            ("4:5", 4.0 / 5.0),
            ("5:4", 5.0 / 4.0),
            ("9:16", 9.0 / 16.0),
            ("16:9", 16.0 / 9.0)
        ]
        return candidates.min(by: { abs($0.1 - ratio) < abs($1.1 - ratio) })?.0 ?? "3:4"
    }

    private static func encodeImageAsJPEG(url: URL, maxLongEdge: CGFloat) throws -> (base64: String, size: CGSize) {
        var ci = try ImageLiveRenderer.loadOrientedCIImage(from: url)
        let longEdge = max(ci.extent.width, ci.extent.height)
        if longEdge > maxLongEdge {
            let scale = maxLongEdge / longEdge
            ci = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }
        let rect = CGRect(
            x: 0,
            y: 0,
            width: ImageLiveRenderer.evenInt(ci.extent.width),
            height: ImageLiveRenderer.evenInt(ci.extent.height)
        )
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let cg = ctx.createCGImage(ci, from: rect) else {
            throw GeminiImageError.imageEncodingFailed
        }
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw GeminiImageError.imageEncodingFailed
        }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw GeminiImageError.imageEncodingFailed
        }
        return ((buf as Data).base64EncodedString(), rect.size)
    }

    // MARK: - HTTP & JSON extraction

    private static func postInteraction(
        body: [String: Any],
        apiKey: String,
        timeout: TimeInterval
    ) async throws -> [String: Any] {
        guard let url = URL(string: endpoint) else {
            throw GeminiImageError.invalidEndpoint
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue(apiRevision, forHTTPHeaderField: "Api-Revision")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiImageError.apiError(-1, "Invalid HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {
            let msg = extractErrorMessage(from: data)
            throw GeminiImageError.apiError(http.statusCode, msg)
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private static func collectContentBlocks(from json: [String: Any]) -> [[String: Any]] {
        var blocks: [[String: Any]] = []
        if let outputs = json["outputs"] as? [[String: Any]] {
            blocks.append(contentsOf: outputs)
        }
        if let steps = json["steps"] as? [[String: Any]] {
            for step in steps {
                if let content = step["content"] as? [[String: Any]] {
                    blocks.append(contentsOf: content)
                }
            }
        }
        return blocks
    }

    private static func extractImageData(from json: [String: Any]) throws -> (Data, String) {
        for block in collectContentBlocks(from: json) {
            guard (block["type"] as? String) == "image" else { continue }
            if let b64 = block["data"] as? String,
               let decoded = Data(base64Encoded: b64), !decoded.isEmpty {
                let mime = (block["mime_type"] as? String) ?? ""
                let ext: String
                if mime.contains("jpeg") || mime.contains("jpg") {
                    ext = "jpg"
                } else if mime.contains("webp") {
                    ext = "webp"
                } else if decoded.prefix(2) == Data([0xFF, 0xD8]) {
                    ext = "jpg"
                } else {
                    ext = "png"
                }
                return (decoded, ext)
            }
        }
        throw GeminiImageError.noImageReturned
    }

    private static func extractTextResponse(from json: [String: Any]) -> String? {
        let texts = collectContentBlocks(from: json).compactMap { block -> String? in
            guard (block["type"] as? String) == "text" else { return nil }
            return block["text"] as? String
        }
        let joined = texts.joined()
        return joined.isEmpty ? nil : joined
    }

    private static func extractErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let err = json["error"] as? [String: Any],
           let msg = err["message"] as? String {
            return msg
        }
        return String(data: data, encoding: .utf8)?.prefix(240).description ?? "Unknown error"
    }
}
