import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
import ImageIO

enum LocalLiveRendererError: LocalizedError {
    case failedToLoadImage
    case writerCreationFailed(String)
    case pixelBufferPoolMissing
    case pixelBufferCreationFailed
    case frameRenderFailed
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .failedToLoadImage:
            return "无法解码这张照片，请换一张再试。"
        case .writerCreationFailed(let detail):
            return "无法初始化视频写入器：\(detail)"
        case .pixelBufferPoolMissing:
            return "视频像素缓冲池未初始化。"
        case .pixelBufferCreationFailed:
            return "无法分配视频帧缓冲。"
        case .frameRenderFailed:
            return "渲染封面帧失败。"
        case .writeFailed(let detail):
            return "写入实况视频失败：\(detail)"
        }
    }
}

/// 把单张静态图渲染成带镜头动效的短视频 + 封面帧（CoreImage + AVAssetWriter，全程本机完成）。
/// 算法与 macOS 版 `ImageLiveRenderer` 保持一致：手持呼吸 / 拉焦 / 热气 / 缓慢推近 / 暖阳 / 推近定格。
enum LocalLiveRenderer {

    // MARK: - Image loading

    static func loadOrientedCIImage(from url: URL) throws -> CIImage {
        if let ci = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]),
           ci.extent.width > 0, ci.extent.height > 0 {
            let origin = ci.extent.origin
            return origin == .zero
                ? ci
                : ci.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y))
        }
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cg = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) {
            return CIImage(cgImage: cg)
        }
        throw LocalLiveRendererError.failedToLoadImage
    }

    static func evenInt(_ value: CGFloat) -> Int {
        let rounded = max(2, Int(round(value)))
        return rounded % 2 == 0 ? rounded : max(2, rounded - 1)
    }

    // MARK: - Cover image extraction

    static func renderCoverCGImage(
        sourceURL: URL,
        template: ImageMotionTemplate,
        duration: Double,
        targetSize: CGSize,
        progressOverride: Double? = nil
    ) throws -> CGImage {
        let rawCI = try loadOrientedCIImage(from: sourceURL)
        let gradedBase = prepareBaseImage(rawCI: rawCI, targetSize: targetSize)
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        let steamTile = template == .steaming ? makeSteamNoiseTile(size: targetSize, context: ctx) : nil
        let frameCI = renderTemplateFrame(
            base: gradedBase,
            targetSize: targetSize,
            template: template,
            progress: progressOverride ?? template.coverFraction,
            duration: duration,
            steamTile: steamTile
        )
        let outRect = CGRect(origin: .zero, size: targetSize)
        guard let cg = ctx.createCGImage(frameCI, from: outRect) else {
            throw LocalLiveRendererError.frameRenderFailed
        }
        return cg
    }

    // MARK: - Local CoreImage MOV rendering

    static func renderLocalVideo(
        sourceURL: URL,
        template: ImageMotionTemplate,
        duration: Double,
        targetSize: CGSize,
        fps: Int,
        bitrate: Int,
        progressHandler: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let clampedDuration = min(max(duration, 1.0), 4.0)
        let width = evenInt(targetSize.width)
        let height = evenInt(targetSize.height)
        let resolvedSize = CGSize(width: width, height: height)
        let fpsValue = max(1, fps)
        let resolvedBitrate = max(1_000_000, bitrate)
        let templateCopy = template

        return try await Task.detached(priority: .userInitiated) {
            let rawCI = try loadOrientedCIImage(from: sourceURL)
            let totalFrames = max(2, Int(round(clampedDuration * Double(fpsValue))))

            let ctx = CIContext(options: [.useSoftwareRenderer: false])
            let preparedBase = prepareBaseImage(rawCI: rawCI, targetSize: resolvedSize)
            let steamTile = templateCopy == .steaming ? makeSteamNoiseTile(size: resolvedSize, context: ctx) : nil

            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("lpm_local_\(UUID().uuidString)")
                .appendingPathExtension("mov")
            try? FileManager.default.removeItem(at: outputURL)

            let writer: AVAssetWriter
            do {
                writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)
            } catch {
                throw LocalLiveRendererError.writerCreationFailed(error.localizedDescription)
            }

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: resolvedBitrate,
                    AVVideoExpectedSourceFrameRateKey: fpsValue,
                    AVVideoMaxKeyFrameIntervalKey: fpsValue
                ]
            ]

            let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            writerInput.expectsMediaDataInRealTime = false

            let pixelAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: writerInput,
                sourcePixelBufferAttributes: pixelAttrs
            )

            guard writer.canAdd(writerInput) else {
                throw LocalLiveRendererError.writerCreationFailed("Cannot add video writer input.")
            }
            writer.add(writerInput)

            guard writer.startWriting() else {
                throw LocalLiveRendererError.writerCreationFailed(writer.error?.localizedDescription ?? "unknown")
            }
            writer.startSession(atSourceTime: .zero)

            guard let pool = adaptor.pixelBufferPool else {
                throw LocalLiveRendererError.pixelBufferPoolMissing
            }

            let renderBounds = CGRect(origin: .zero, size: resolvedSize)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

            for frameIdx in 0..<totalFrames {
                if Task.isCancelled {
                    writer.cancelWriting()
                    try? FileManager.default.removeItem(at: outputURL)
                    throw CancellationError()
                }

                while !writerInput.isReadyForMoreMediaData {
                    if writer.status == .failed || writer.status == .cancelled {
                        throw LocalLiveRendererError.writeFailed(
                            writer.error?.localizedDescription ?? "Writer aborted"
                        )
                    }
                    try await Task.sleep(nanoseconds: 5_000_000)
                }

                var pixelBufferOut: CVPixelBuffer?
                let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
                guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
                    throw LocalLiveRendererError.pixelBufferCreationFailed
                }

                let u = totalFrames > 1 ? Double(frameIdx) / Double(totalFrames - 1) : 0.0
                autoreleasepool {
                    let frameCI = renderTemplateFrame(
                        base: preparedBase,
                        targetSize: resolvedSize,
                        template: templateCopy,
                        progress: u,
                        duration: clampedDuration,
                        steamTile: steamTile
                    )
                    ctx.render(frameCI, to: pixelBuffer, bounds: renderBounds, colorSpace: colorSpace)
                }

                let pts = CMTime(value: Int64(frameIdx), timescale: Int32(fpsValue))
                if !adaptor.append(pixelBuffer, withPresentationTime: pts) {
                    throw LocalLiveRendererError.writeFailed(
                        writer.error?.localizedDescription ?? "Failed to append frame \(frameIdx)"
                    )
                }

                if frameIdx % 3 == 0 || frameIdx == totalFrames - 1 {
                    progressHandler?(Double(frameIdx + 1) / Double(totalFrames))
                }
            }

            writerInput.markAsFinished()
            await writer.finishWriting()

            guard writer.status == .completed else {
                throw LocalLiveRendererError.writeFailed(writer.error?.localizedDescription ?? "Finish failed")
            }
            return outputURL
        }.value
    }

    // MARK: - CoreImage template rendering helpers

    /// Scales source to targetSize (aspect-fill center crop) and rasterizes once so per-frame
    /// transforms stay cheap.
    private static func prepareBaseImage(rawCI: CIImage, targetSize: CGSize) -> CIImage {
        let srcW = rawCI.extent.width
        let srcH = rawCI.extent.height
        let scale = max(targetSize.width / srcW, targetSize.height / srcH)
        var img = rawCI.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let offsetX = (srcW * scale - targetSize.width) * 0.5
        let offsetY = (srcH * scale - targetSize.height) * 0.5
        let targetRect = CGRect(origin: .zero, size: targetSize)
        img = img.transformed(by: CGAffineTransform(translationX: -offsetX, y: -offsetY))
            .cropped(to: targetRect)

        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        if let cachedCG = ctx.createCGImage(img, from: targetRect) {
            return CIImage(cgImage: cachedCG)
        }
        return img
    }

    private static func smoothstep(_ t: Double) -> Double {
        let x = min(max(t, 0.0), 1.0)
        return x * x * (3.0 - 2.0 * x)
    }

    private static func transformAroundCenter(
        _ image: CIImage,
        targetSize: CGSize,
        scale: Double,
        tx: Double = 0,
        ty: Double = 0,
        angleRadians: Double = 0,
        anchorNormalized: CGPoint = CGPoint(x: 0.5, y: 0.5)
    ) -> CIImage {
        let cx = targetSize.width * anchorNormalized.x
        let cy = targetSize.height * anchorNormalized.y
        var t = CGAffineTransform.identity
        t = t.translatedBy(x: cx + tx, y: cy + ty)
        if angleRadians != 0 {
            t = t.rotated(by: angleRadians)
        }
        t = t.scaledBy(x: scale, y: scale)
        t = t.translatedBy(x: -cx, y: -cy)

        let outRect = CGRect(origin: .zero, size: targetSize)
        return image.clampedToExtent().transformed(by: t).cropped(to: outRect)
    }

    private static func makeSteamNoiseTile(size: CGSize, context: CIContext) -> CIImage? {
        guard let noiseGen = CIFilter(name: "CIRandomGenerator"),
              var noise = noiseGen.outputImage else { return nil }
        let tileW: CGFloat = 256
        let tileH: CGFloat = 384
        noise = noise.cropped(to: CGRect(x: 0, y: 0, width: tileW, height: tileH))

        if let mono = CIFilter(name: "CIColorControls") {
            mono.setValue(noise, forKey: kCIInputImageKey)
            mono.setValue(0.0, forKey: "inputSaturation")
            mono.setValue(1.85, forKey: "inputContrast")
            mono.setValue(-0.22, forKey: "inputBrightness")
            if let o = mono.outputImage { noise = o }
        }

        if let mask = CIFilter(name: "CIMaskToAlpha") {
            mask.setValue(noise, forKey: kCIInputImageKey)
            if let o = mask.outputImage { noise = o }
        }

        noise = noise.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: 0.65, y: 2.8))

        if let motionBlur = CIFilter(name: "CIMotionBlur") {
            motionBlur.setValue(noise, forKey: kCIInputImageKey)
            motionBlur.setValue(22.0, forKey: kCIInputRadiusKey)
            motionBlur.setValue(Double.pi / 2.0, forKey: kCIInputAngleKey)
            if let o = motionBlur.outputImage { noise = o }
        }

        if let blur = CIFilter(name: "CIGaussianBlur") {
            blur.setValue(noise.clampedToExtent(), forKey: kCIInputImageKey)
            blur.setValue(5.5, forKey: kCIInputRadiusKey)
            if let o = blur.outputImage {
                noise = o.cropped(to: CGRect(x: 0, y: 0, width: tileW, height: tileH))
            }
        }

        guard let tileCG = context.createCGImage(noise, from: CGRect(x: 0, y: 0, width: tileW, height: tileH)) else {
            return nil
        }
        let tileCI = CIImage(cgImage: tileCG)
        if let affTile = CIFilter(name: "CIAffineTile") {
            affTile.setValue(tileCI, forKey: kCIInputImageKey)
            affTile.setValue(CGAffineTransform.identity, forKey: kCIInputTransformKey)
            if let tiled = affTile.outputImage {
                return tiled
            }
        }
        return tileCI
    }

    private static func renderTemplateFrame(
        base: CIImage,
        targetSize: CGSize,
        template: ImageMotionTemplate,
        progress u: Double,
        duration: Double,
        steamTile: CIImage?
    ) -> CIImage {
        let w = Double(targetSize.width)
        let h = Double(targetSize.height)
        let outRect = CGRect(origin: .zero, size: targetSize)
        let tSec = u * duration

        switch template {
        case .handheldLive:
            // Ultra-subtle iPhone handheld breathing (~1.5-2px on 720p, ~0.11 deg tilt)
            let dx = sin(2.0 * .pi * 0.55 * tSec) * (w * 0.0018)
                   + sin(2.0 * .pi * 1.45 * tSec + 1.1) * (w * 0.0007)
            let dy = cos(2.0 * .pi * 0.70 * tSec + 0.4) * (h * 0.0018)
                   + cos(2.0 * .pi * 1.65 * tSec + 2.0) * (h * 0.0007)
            let angle = sin(2.0 * .pi * 0.45 * tSec) * 0.0019
            let scale = 1.012 + 0.0035 * sin(.pi * u)
            return transformAroundCenter(base, targetSize: targetSize, scale: scale, tx: dx, ty: dy, angleRadians: angle)

        case .focusPull:
            // First ~0.58s: blur drops from 10.5 -> 0; scale settles from 1.040 -> 1.014
            let focusWindow = min(1.0, tSec / 0.58)
            let blurRadius = 10.5 * pow(max(0.0, 1.0 - focusWindow), 2.2)
            let zoom = 1.040 - 0.026 * smoothstep(focusWindow) + 0.004 * smoothstep(max(0, (u - 0.3) / 0.7))
            let dx = sin(2.0 * .pi * 0.6 * tSec) * (w * 0.0016) * (1.0 - 0.5 * smoothstep(u))
            var img = transformAroundCenter(base, targetSize: targetSize, scale: zoom, tx: dx, ty: 0)
            if blurRadius > 0.12, let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(img.clampedToExtent(), forKey: kCIInputImageKey)
                blur.setValue(blurRadius, forKey: kCIInputRadiusKey)
                if let o = blur.outputImage { img = o.cropped(to: outRect) }
            }
            return img

        case .steaming:
            // Almost-still handheld breath + delicate wispy rising steam + subtle heat shimmer
            let breathScale = 1.010 + 0.003 * sin(.pi * u)
            let dx = sin(2.0 * .pi * 0.5 * tSec) * (w * 0.0013)
            let dy = cos(2.0 * .pi * 0.65 * tSec) * (h * 0.0011)
            var img = transformAroundCenter(base, targetSize: targetSize, scale: breathScale, tx: dx, ty: dy)

            if let tile = steamTile {
                // Two thin wispy streams rising gently at staggered speeds and slight sway
                let driftY1 = tSec * (h * 0.15)
                let driftX1 = sin(2.0 * .pi * 0.55 * tSec) * (w * 0.018)
                let steam1 = tile
                    .transformed(by: CGAffineTransform(scaleX: w / 520.0, y: h / 460.0))
                    .transformed(by: CGAffineTransform(translationX: driftX1, y: driftY1))
                    .cropped(to: outRect)

                let driftY2 = tSec * (h * 0.10) + 120.0
                let driftX2 = cos(2.0 * .pi * 0.42 * tSec + 1.1) * (w * 0.015) + 60.0
                let steam2 = tile
                    .transformed(by: CGAffineTransform(scaleX: w / 640.0, y: h / 540.0))
                    .transformed(by: CGAffineTransform(translationX: driftX2, y: driftY2))
                    .cropped(to: outRect)

                var combinedSteam = steam1
                if let screenPair = CIFilter(name: "CIScreenBlendMode") {
                    screenPair.setValue(steam2, forKey: kCIInputImageKey)
                    screenPair.setValue(steam1, forKey: kCIInputBackgroundImageKey)
                    if let o = screenPair.outputImage { combinedSteam = o.cropped(to: outRect) }
                }

                // Vertical soft oval mask centered over upper-middle dish so steam tapers naturally
                let stretchedMask = CIFilter(name: "CIRadialGradient").flatMap { radial -> CIImage? in
                    radial.setValue(CIVector(x: w * 0.5, y: h * 0.54), forKey: "inputCenter")
                    radial.setValue(min(w, h) * 0.05, forKey: "inputRadius0")
                    radial.setValue(min(w, h) * 0.36, forKey: "inputRadius1")
                    radial.setValue(CIColor(red: 1, green: 1, blue: 1, alpha: 1.0), forKey: "inputColor0")
                    radial.setValue(CIColor(red: 1, green: 1, blue: 1, alpha: 0.0), forKey: "inputColor1")
                    return radial.outputImage?
                        .transformed(by: CGAffineTransform(translationX: -w * 0.5, y: -h * 0.54))
                        .transformed(by: CGAffineTransform(scaleX: 0.85, y: 1.35))
                        .transformed(by: CGAffineTransform(translationX: w * 0.5, y: h * 0.58))
                        .cropped(to: outRect)
                }

                if let maskShape = stretchedMask {
                    // 1) Localized subtle hot-air shimmer inside steam plume only
                    let neutralGray = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1.0)).cropped(to: outRect)
                    if let shimmerScale = CIFilter(name: "CIColorMatrix") {
                        shimmerScale.setValue(combinedSteam, forKey: kCIInputImageKey)
                        shimmerScale.setValue(CIVector(x: 0, y: 0, z: 0, w: 0.55), forKey: "inputAVector")
                        if let semiSteam = shimmerScale.outputImage?.cropped(to: outRect),
                           let maskMult = CIFilter(name: "CIMultiplyCompositing") {
                            maskMult.setValue(semiSteam, forKey: kCIInputImageKey)
                            maskMult.setValue(maskShape, forKey: kCIInputBackgroundImageKey)
                            if let maskedDisp = maskMult.outputImage?.cropped(to: outRect),
                               let overGray = CIFilter(name: "CISourceOverCompositing") {
                                overGray.setValue(maskedDisp, forKey: kCIInputImageKey)
                                overGray.setValue(neutralGray, forKey: kCIInputBackgroundImageKey)
                                if let dispMap = overGray.outputImage?.cropped(to: outRect),
                                   let displace = CIFilter(name: "CIDisplacementDistortion") {
                                    displace.setValue(img.clampedToExtent(), forKey: kCIInputImageKey)
                                    displace.setValue(dispMap, forKey: "inputDisplacementImage")
                                    displace.setValue(2.0, forKey: "inputScale")
                                    if let shimmered = displace.outputImage {
                                        img = shimmered.cropped(to: outRect)
                                    }
                                }
                            }
                        }
                    }

                    // 2) Subtle translucent wisps blended cleanly (peak alpha ~0.11)
                    if let alphaScale = CIFilter(name: "CIColorMatrix") {
                        alphaScale.setValue(maskShape, forKey: kCIInputImageKey)
                        alphaScale.setValue(CIVector(x: 0, y: 0, z: 0, w: 0.115), forKey: "inputAVector")
                        if let softMask = alphaScale.outputImage?.cropped(to: outRect),
                           let mult = CIFilter(name: "CIMultiplyCompositing") {
                            mult.setValue(combinedSteam, forKey: kCIInputImageKey)
                            mult.setValue(softMask, forKey: kCIInputBackgroundImageKey)
                            if let maskedSteam = mult.outputImage?.cropped(to: outRect),
                               let screen = CIFilter(name: "CIScreenBlendMode") {
                                screen.setValue(maskedSteam, forKey: kCIInputImageKey)
                                screen.setValue(img, forKey: kCIInputBackgroundImageKey)
                                if let blended = screen.outputImage?.cropped(to: outRect) {
                                    img = blended
                                }
                            }
                        }
                    }
                }
            }
            return img

        case .slowZoomIn:
            // Organic handheld lean-in + quick initial autofocus settle
            let approach = 1.0 - pow(1.0 - min(max(u, 0.0), 1.0), 2.1)
            let swayDecay = 1.0 - 0.72 * smoothstep(u)
            let scale = 1.008 + 0.034 * approach
            let dx = sin(2.0 * .pi * 0.65 * tSec) * (w * 0.0018) * swayDecay
            let dy = cos(2.0 * .pi * 0.80 * tSec + 0.5) * (h * 0.0015) * swayDecay
            let angle = sin(2.0 * .pi * 0.50 * tSec) * 0.0013 * swayDecay
            var img = transformAroundCenter(
                base,
                targetSize: targetSize,
                scale: scale,
                tx: dx,
                ty: dy,
                angleRadians: angle,
                anchorNormalized: CGPoint(x: 0.5, y: 0.45)
            )
            let settleWindow = min(1.0, tSec / 0.28)
            let microBlur = 1.35 * pow(max(0.0, 1.0 - settleWindow), 2.0)
            if microBlur > 0.1, let blur = CIFilter(name: "CIGaussianBlur") {
                blur.setValue(img.clampedToExtent(), forKey: kCIInputImageKey)
                blur.setValue(microBlur, forKey: kCIInputRadiusKey)
                if let o = blur.outputImage { img = o.cropped(to: outRect) }
            }
            return img

        case .warmSunlight:
            let scale = 1.012 + 0.008 * smoothstep(u)
            let dx = sin(2.0 * .pi * 0.45 * tSec) * (w * 0.0014)
            var img = transformAroundCenter(base, targetSize: targetSize, scale: scale, tx: dx, ty: 0)

            let wave = 0.5 - 0.5 * cos(2.0 * .pi * u)
            if let exp = CIFilter(name: "CIExposureAdjust") {
                exp.setValue(img, forKey: kCIInputImageKey)
                exp.setValue(0.13 * wave, forKey: "inputEV")
                if let o = exp.outputImage { img = o.cropped(to: outRect) }
            }
            if let temp = CIFilter(name: "CITemperatureAndTint") {
                temp.setValue(img, forKey: kCIInputImageKey)
                temp.setValue(CIVector(x: 6500.0, y: 0), forKey: "inputNeutral")
                temp.setValue(CIVector(x: 6500.0 + 360.0 * wave, y: 0), forKey: "inputTargetNeutral")
                if let o = temp.outputImage { img = o.cropped(to: outRect) }
            }

            let sweep = -0.15 + 0.9 * u
            if let beam = CIFilter(name: "CIRadialGradient") {
                beam.setValue(CIVector(x: w * (0.25 + 0.5 * sweep), y: h * (0.82 - 0.16 * sweep)), forKey: "inputCenter")
                beam.setValue(min(w, h) * 0.05, forKey: "inputRadius0")
                beam.setValue(min(w, h) * 0.65, forKey: "inputRadius1")
                beam.setValue(CIColor(red: 1.0, green: 0.93, blue: 0.78, alpha: 0.14 * (0.4 + 0.6 * wave)), forKey: "inputColor0")
                beam.setValue(CIColor(red: 1.0, green: 0.93, blue: 0.78, alpha: 0.0), forKey: "inputColor1")
                if let beamImg = beam.outputImage?.cropped(to: outRect),
                   let screen = CIFilter(name: "CIScreenBlendMode") {
                    screen.setValue(beamImg, forKey: kCIInputImageKey)
                    screen.setValue(img, forKey: kCIInputBackgroundImageKey)
                    if let o = screen.outputImage { img = o.cropped(to: outRect) }
                }
            }
            return img

        case .dollyHold:
            // Move gently during [0, 0.65], then settle rock-solid at 1.036x for [0.65, 1.0]
            let moveProgress = min(1.0, u / 0.65)
            let eased = smoothstep(moveProgress)
            let decay = 1.0 - eased
            let scale = 1.008 + 0.028 * eased
            let dx = sin(2.0 * .pi * 0.85 * tSec) * (w * 0.0018) * decay
            let dy = cos(2.0 * .pi * 0.75 * tSec) * (h * 0.0016) * decay
            let angle = sin(2.0 * .pi * 0.60 * tSec) * 0.0018 * decay
            return transformAroundCenter(
                base,
                targetSize: targetSize,
                scale: scale,
                tx: dx,
                ty: dy,
                angleRadians: angle,
                anchorNormalized: CGPoint(x: 0.5, y: 0.46)
            )
        }
    }
}
