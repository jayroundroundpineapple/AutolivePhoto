import Foundation

struct FileQueueItem: Identifiable, Equatable {
    static let supportedVideoExtensions: Set<String> = ["mov", "mp4", "m4v", "avi", "mkv"]
    static let supportedImageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "webp", "tif", "tiff", "bmp"]
    static let supportedExtensions: Set<String> = supportedVideoExtensions.union(supportedImageExtensions)

    let id = UUID()
    let url: URL
    var name: String { url.lastPathComponent }
    var isImage: Bool { Self.supportedImageExtensions.contains(url.pathExtension.lowercased()) }
    static func == (a: FileQueueItem, b: FileQueueItem) -> Bool { a.url == b.url }
}
