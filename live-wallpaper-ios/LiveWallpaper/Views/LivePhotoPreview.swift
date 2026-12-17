import SwiftUI
import Photos
import PhotosUI

/// 用 `PHLivePhotoView` 展示 App 内的真实实况照片（不是普通视频预览）。
struct LivePhotoPreview: UIViewRepresentable {
    let stillURL: URL
    let videoURL: URL
    let placeholder: UIImage?
    var autoPlay: Bool = true

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.backgroundColor = .clear
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.addGestureRecognizer(view.playbackGestureRecognizer)
        context.coordinator.load(
            stillURL: stillURL,
            videoURL: videoURL,
            placeholder: placeholder,
            autoPlay: autoPlay,
            into: view
        )
        return view
    }

    func updateUIView(_ uiView: PHLivePhotoView, context: Context) {
        // 每个壁纸包用 `.id(pack.id)` 重建视图，这里无需处理切换。
    }

    static func dismantleUIView(_ uiView: PHLivePhotoView, coordinator: Coordinator) {
        coordinator.cancel()
        uiView.stopPlayback()
    }

    final class Coordinator {
        private var requestID: PHLivePhotoRequestID?

        func load(
            stillURL: URL,
            videoURL: URL,
            placeholder: UIImage?,
            autoPlay: Bool,
            into view: PHLivePhotoView
        ) {
            cancel()
            requestID = PHLivePhoto.request(
                withResourceFileURLs: [stillURL, videoURL],
                placeholderImage: placeholder,
                targetSize: CGSize(width: 640, height: 1384),
                contentMode: .aspectFit
            ) { [weak view] livePhoto, _ in
                DispatchQueue.main.async {
                    guard let view, let livePhoto else { return }
                    view.livePhoto = livePhoto
                    guard autoPlay else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak view] in
                        guard let view, view.window != nil else { return }
                        view.startPlayback(with: .full)
                    }
                }
            }
        }

        func cancel() {
            if let requestID {
                PHLivePhoto.cancelRequest(withRequestID: requestID)
                self.requestID = nil
            }
        }
    }
}
