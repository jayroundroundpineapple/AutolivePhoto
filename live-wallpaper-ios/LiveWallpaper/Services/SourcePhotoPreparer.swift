import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum SourcePhotoError: LocalizedError {
    case unreadable
    case couldNotCreateDestination
    case couldNotWrite

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "无法读取这张照片，请换一张 JPG / PNG / HEIC 图片再试。"
        case .couldNotCreateDestination:
            return "无法创建临时图片文件。"
        case .couldNotWrite:
            return "无法保存选中的照片，请检查存储空间后重试。"
        }
    }
}

/// 把系统照片选择器返回的原始数据整理成一张方向正确、长边不超过 4096px 的临时 JPEG：
/// - 自动应用 EXIF 方向，避免竖拍照片旋转 90°
/// - 限制解码尺寸，避免 4800 万像素原图占用过多内存
/// - 保存为临时文件后交给渲染器按 9:19.5 居中裁切
enum SourcePhotoPreparer {
    struct Prepared {
        let url: URL
        let image: UIImage
    }

    static func prepare(data: Data) throws -> Prepared {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw SourcePhotoError.unreadable
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw SourcePhotoError.unreadable
        }
        let image = UIImage(cgImage: cgImage)

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LiveSource", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("source_\(UUID().uuidString)").appendingPathExtension("jpg")

        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw SourcePhotoError.couldNotCreateDestination
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.96]
        CGImageDestinationAddImage(destination, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw SourcePhotoError.couldNotWrite
        }

        return Prepared(url: url, image: image)
    }

    static func cleanup(_ url: URL?) {
        guard let url, url.path.contains("/LiveSource/") else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
