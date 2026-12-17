import Foundation
import Photos

enum LivePhotoSaveError: LocalizedError {
    case missingAsset
    case permissionDenied
    case permissionRestricted
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingAsset:
            return "实况素材不完整，请重新同步壁纸包后再试。"
        case .permissionDenied:
            return "没有相册写入权限。请在系统设置中允许添加照片，然后回到这里重试。"
        case .permissionRestricted:
            return "当前设备限制了相册访问，无法保存实况照片。"
        case .saveFailed(let reason):
            return "系统未能写入这张实况照片：\(reason)"
        }
    }

    var needsSettings: Bool {
        switch self {
        case .permissionDenied, .permissionRestricted: return true
        default: return false
        }
    }
}

enum LivePhotoSaver {
    /// 把包内的 `jpg + mov` 作为一张实况照片写入系统相册。
    /// 只申请 `.addOnly`（添加照片）权限，不读取相册内容。
    @MainActor
    static func save(pack: WallpaperPack) async throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: pack.stillURL.path),
              fm.fileExists(atPath: pack.videoURL.path) else {
            throw LivePhotoSaveError.missingAsset
        }

        let stillURL = pack.stillURL
        let videoURL = pack.videoURL

        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }

        switch status {
        case .authorized, .limited:
            break
        case .restricted:
            throw LivePhotoSaveError.permissionRestricted
        case .denied, .notDetermined:
            throw LivePhotoSaveError.permissionDenied
        @unknown default:
            throw LivePhotoSaveError.permissionDenied
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()

                let stillOptions = PHAssetResourceCreationOptions()
                stillOptions.originalFilename = stillURL.lastPathComponent
                request.addResource(with: .photo, fileURL: stillURL, options: stillOptions)

                let videoOptions = PHAssetResourceCreationOptions()
                videoOptions.originalFilename = videoURL.lastPathComponent
                request.addResource(with: .pairedVideo, fileURL: videoURL, options: videoOptions)
            }
        } catch {
            throw LivePhotoSaveError.saveFailed(error.localizedDescription)
        }
    }
}
