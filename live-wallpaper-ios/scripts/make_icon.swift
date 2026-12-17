#!/usr/bin/env swift
// 生成 App 图标（1024×1024，无文字）：深夜极光背景 + 暖光球体 + 实况同心圆环。
// 用法：swift live-wallpaper-ios/scripts/make_icon.swift live-wallpaper-ios/LiveWallpaper/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let side = 1024
let canvas = CGFloat(side)
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil,
    width: side,
    height: side,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: cs,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

func linearGradient(_ colors: [CGColor], _ locations: [CGFloat], from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations)!
    ctx.drawLinearGradient(gradient, start: from, end: to, options: [])
}

func radialGlow(center: CGPoint, radius: CGFloat, color: CGColor) {
    let clear = color.copy(alpha: 0)!
    let gradient = CGGradient(colorsSpace: cs, colors: [color, clear] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

// 1. 深夜蓝紫 → 暖紫背景
linearGradient(
    [c(0.03, 0.045, 0.12), c(0.065, 0.05, 0.16), c(0.13, 0.06, 0.13)],
    [0, 0.55, 1],
    from: CGPoint(x: 0, y: canvas),
    to: CGPoint(x: canvas, y: 0)
)

// 2. 极光光晕
radialGlow(center: CGPoint(x: 210, y: 220), radius: 700, color: c(1.0, 0.42, 0.16, 0.82))
radialGlow(center: CGPoint(x: 850, y: 840), radius: 640, color: c(0.24, 0.42, 1.0, 0.62))
radialGlow(center: CGPoint(x: 560, y: 470), radius: 560, color: c(0.76, 0.24, 0.60, 0.30))

let center = CGPoint(x: 512, y: 512)

func ring(
    radius: CGFloat,
    width: CGFloat,
    color: CGColor,
    from: CGFloat = 0,
    to: CGFloat = .pi * 2,
    dash: [CGFloat]? = nil
) {
    ctx.saveGState()
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    if let dash { ctx.setLineDash(phase: 0, lengths: dash) }
    ctx.addArc(center: center, radius: radius, startAngle: from, endAngle: to, clockwise: false)
    ctx.strokePath()
    ctx.restoreGState()
}

func dot(angle: CGFloat, radius: CGFloat, size: CGFloat, alpha: CGFloat) {
    let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    radialGlow(center: point, radius: size * 4, color: c(1, 0.9, 0.7, alpha * 0.5))
    ctx.setFillColor(c(1, 0.96, 0.88, alpha))
    ctx.fillEllipse(in: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
}

// 3. 实况同心圆环
ring(radius: 392, width: 7, color: c(1, 1, 1, 0.20), dash: [0.1, 34])
ring(radius: 340, width: 3, color: c(1, 1, 1, 0.10))
ring(radius: 272, width: 5, color: c(1, 1, 1, 0.16))
ring(radius: 222, width: 5, color: c(1, 0.92, 0.80, 0.30))

// 暖色弧（右上）与冷色弧（左下）暗示“动态”
ring(radius: 340, width: 14, color: c(1.0, 0.78, 0.40, 0.95), from: 0.05 * .pi, to: 0.43 * .pi)
ring(radius: 272, width: 10, color: c(0.58, 0.80, 1.0, 0.80), from: 1.06 * .pi, to: 1.40 * .pi)

// 轨道星点
dot(angle: 0.62 * .pi, radius: 392, size: 9, alpha: 0.85)
dot(angle: 0.84 * .pi, radius: 392, size: 6, alpha: 0.60)
dot(angle: 1.70 * .pi, radius: 392, size: 7, alpha: 0.70)

// 4. 中心暖光球体
radialGlow(center: center, radius: 380, color: c(1.0, 0.60, 0.28, 0.50))

let orbRadius: CGFloat = 166
let orbRect = CGRect(x: center.x - orbRadius, y: center.y - orbRadius, width: orbRadius * 2, height: orbRadius * 2)

ctx.saveGState()
ctx.addEllipse(in: orbRect)
ctx.clip()

let orbGradient = CGGradient(
    colorsSpace: cs,
    colors: [
        c(1.0, 1.0, 0.98, 1.0),
        c(1.0, 0.93, 0.78, 1.0),
        c(1.0, 0.74, 0.42, 1.0),
        c(0.93, 0.42, 0.28, 1.0),
        c(0.45, 0.14, 0.30, 1.0)
    ] as CFArray,
    locations: [0.0, 0.22, 0.50, 0.78, 1.0]
)!
ctx.drawRadialGradient(
    orbGradient,
    startCenter: CGPoint(x: 450, y: 585),
    startRadius: 0,
    endCenter: CGPoint(x: 560, y: 470),
    endRadius: 320,
    options: [.drawsAfterEndLocation]
)

// 高光斑与底部暖反光
radialGlow(center: CGPoint(x: 445, y: 592), radius: 96, color: c(1, 1, 1, 0.78))
radialGlow(center: CGPoint(x: 600, y: 365), radius: 140, color: c(1.0, 0.58, 0.30, 0.35))
ctx.restoreGState()

// 球体细边
ctx.saveGState()
ctx.setStrokeColor(c(1, 0.95, 0.86, 0.32))
ctx.setLineWidth(3)
ctx.addEllipse(in: orbRect)
ctx.strokePath()
ctx.restoreGState()

// 5. 输出 PNG
let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "AppIcon-1024.png"
let outputURL = URL(fileURLWithPath: outputPath)
guard let image = ctx.makeImage(),
      let destination = CGImageDestinationCreateWithURL(
          outputURL as CFURL,
          UTType.png.identifier as CFString,
          1,
          nil
      ) else {
    fatalError("无法创建输出文件：\(outputPath)")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    fatalError("写入 PNG 失败：\(outputPath)")
}
print("icon written: \(outputPath)")
