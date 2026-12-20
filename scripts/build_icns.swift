#!/usr/bin/env swift
import AppKit
import CoreGraphics
import CoreImage
import Foundation

private func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r / 255.0, g / 255.0, b / 255.0, a])!
}

/// 生成苹果风格的平滑连续曲率圆角矩形路径（Superellipse n = 4.9）
private func makeSquirclePath(in rect: CGRect, steps: Int = 360) -> CGPath {
    let cx = rect.midX
    let cy = rect.midY
    let rx = rect.width / 2.0
    let ry = rect.height / 2.0
    let exponent = 2.0 / 4.9

    let path = CGMutablePath()
    for i in 0..<steps {
        let theta = (Double(i) / Double(steps)) * 2.0 * Double.pi
        let cosT = cos(theta)
        let sinT = sin(theta)
        let x = cx + rx * CGFloat(copysign(pow(abs(cosT), exponent), cosT))
        let y = cy + ry * CGFloat(copysign(pow(abs(sinT), exponent), sinT))
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

private func loadSquareCGImage(from url: URL) throws -> CGImage {
    guard let nsImage = NSImage(contentsOf: url),
          let rawCG = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        throw NSError(domain: "BuildIcns", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot load image at \(url.path)"])
    }
    let w = rawCG.width
    let h = rawCG.height
    let squareCG: CGImage
    if w == h {
        squareCG = rawCG
    } else {
        let side = min(w, h)
        let cropRect = CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side)
        guard let cropped = rawCG.cropping(to: cropRect) else {
            throw NSError(domain: "BuildIcns", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to center-crop source image"])
        }
        squareCG = cropped
    }

    // 轻量去噪抹平人眼不可见的胶片颗粒，大幅降低最终 PNG 体积同时保留金属拉丝质感
    let ciInput = CIImage(cgImage: squareCG)
    let denoised = ciInput.applyingFilter("CINoiseReduction", parameters: [
        "inputNoiseLevel": 0.03,
        "inputSharpness": 0.45
    ])
    let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    return ciContext.createCGImage(denoised, from: ciInput.extent) ?? squareCG
}

private func drawIcon(sourceImage: CGImage, in ctx: CGContext, pixelSize: Int) {
    let s = CGFloat(pixelSize) / 1024.0
    ctx.saveGState()
    ctx.scaleBy(x: s, y: s)

    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = makeSquirclePath(in: squircleRect)

    // 1. 柔和苹果标准投影（完全保留在 100px 安全透明边距内）
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 20, color: rgba(0, 0, 0, 0.28))
    ctx.addPath(squirclePath)
    ctx.setFillColor(rgba(20, 20, 22, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. 裁切为连续曲率 Squircle 并铺满源画作
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()
    ctx.draw(sourceImage, in: squircleRect)
    ctx.restoreGState()

    // 3. 极细内侧玻璃高光描边，确保浅/深背景下边缘都很清晰
    let rimWidth: CGFloat = pixelSize >= 64 ? 3.2 : 7.0
    let rimRect = squircleRect.insetBy(dx: rimWidth / 2.0, dy: rimWidth / 2.0)
    let rimPath = makeSquirclePath(in: rimRect)
    let strokedRim = rimPath.copy(strokingWithWidth: rimWidth, lineCap: .round, lineJoin: .round, miterLimit: 4.0)

    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    ctx.saveGState()
    ctx.addPath(strokedRim)
    ctx.clip()
    if let rimGrad = CGGradient(
        colorsSpace: cs,
        colors: [rgba(255, 255, 255, 0.36), rgba(255, 255, 255, 0.08)] as CFArray,
        locations: [0.0, 1.0]
    ) {
        ctx.drawLinearGradient(
            rimGrad,
            start: CGPoint(x: 512, y: 924),
            end: CGPoint(x: 512, y: 100),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.restoreGState()
}

private func renderCGImage(sourceImage: CGImage, pixelSize: Int) -> CGImage? {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    drawIcon(sourceImage: sourceImage, in: ctx, pixelSize: pixelSize)
    return ctx.makeImage()
}

private func writePNG(sourceImage: CGImage, pixelSize: Int, to url: URL) throws {
    guard let cgImage = renderCGImage(sourceImage: sourceImage, pixelSize: pixelSize) else {
        throw NSError(domain: "BuildIcns", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to render \(pixelSize)px image"])
    }

    // 对 RGB 通道做 6-bit 温和量化（完整保留 8-bit Alpha，确保圆角与阴影丝滑）以显著减小体积
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    var raw = [UInt8](repeating: 0, count: pixelSize * pixelSize * 4)
    guard let qCtx = CGContext(
        data: &raw,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: pixelSize * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "BuildIcns", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate pixel buffer"])
    }
    qCtx.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    for idx in stride(from: 0, to: raw.count, by: 4) {
        if raw[idx + 3] == 255 {
            raw[idx] = UInt8(min(255, Int(raw[idx]) + 2)) & 0xFC
            raw[idx + 1] = UInt8(min(255, Int(raw[idx + 1]) + 2)) & 0xFC
            raw[idx + 2] = UInt8(min(255, Int(raw[idx + 2]) + 2)) & 0xFC
        }
    }
    guard let quantizedImage = qCtx.makeImage() else {
        throw NSError(domain: "BuildIcns", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize quantized image"])
    }

    let rep = NSBitmapImageRep(cgImage: quantizedImage)
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "BuildIcns", code: 4, userInfo: [NSLocalizedDescriptionKey: "Failed to encode \(pixelSize)px PNG"])
    }
    try data.write(to: url)
}

private func writePreviewSheet(sourceImage: CGImage, to url: URL) throws {
    let sizes = [256, 128, 64, 32, 16]
    let pad: CGFloat = 24
    let gap: CGFloat = 20
    let rowW = CGFloat(sizes.reduce(0, +)) + CGFloat(sizes.count - 1) * gap + pad * 2
    let rowH: CGFloat = 256 + 36
    let totalH = rowH * 2
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    guard let ctx = CGContext(
        data: nil,
        width: Int(rowW * 2),
        height: Int(totalH * 2),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return }
    ctx.scaleBy(x: 2.0, y: 2.0)

    for (rowIdx, dark) in [false, true].enumerated() {
        let baseY = rowIdx == 0 ? rowH : 0
        ctx.setFillColor(dark ? rgba(28, 30, 34) : rgba(242, 244, 247))
        ctx.fill(CGRect(x: 0, y: baseY, width: rowW, height: rowH))

        var x = pad
        for sz in sizes {
            if let cgImg = renderCGImage(sourceImage: sourceImage, pixelSize: min(1024, sz * 2)) {
                let y = baseY + (rowH - CGFloat(sz)) / 2.0
                ctx.draw(cgImg, in: CGRect(x: x, y: y, width: CGFloat(sz), height: CGFloat(sz)))
            }
            x += CGFloat(sz) + gap
        }
    }

    guard let sheet = ctx.makeImage() else { return }
    let rep = NSBitmapImageRep(cgImage: sheet)
    rep.size = NSSize(width: rowW, height: totalH)
    if let data = rep.representation(using: .png, properties: [:]) {
        try data.write(to: url)
        print("wrote preview: \(url.path)")
    }
}

let scriptDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let rootDir = scriptDir.deletingLastPathComponent()
let resourcesDir = rootDir.appendingPathComponent("Resources", isDirectory: true)
let defaultSourceURL = resourcesDir.appendingPathComponent("AppIconSource.png")
let icnsURL = resourcesDir.appendingPathComponent("AppIcon.icns")

var positionalArgs: [String] = []
var previewPath: String?
var i = 1
while i < CommandLine.arguments.count {
    let arg = CommandLine.arguments[i]
    if arg == "--preview", i + 1 < CommandLine.arguments.count {
        previewPath = CommandLine.arguments[i + 1]
        i += 2
    } else {
        positionalArgs.append(arg)
        i += 1
    }
}

let sourceURL = positionalArgs.first.map { URL(fileURLWithPath: $0) } ?? defaultSourceURL
let sourceImage = try loadSquareCGImage(from: sourceURL)

let fm = FileManager.default
let tempIconset = fm.temporaryDirectory.appendingPathComponent("MenuBarPulse-\(UUID().uuidString).iconset", isDirectory: true)
try fm.createDirectory(at: tempIconset, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tempIconset) }

let iconSpecs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    // 256 和 512 像素各保留一份，避免重复存储相同的 PNG。
    ("icon_256x256@2x.png", 512)
]

for (filename, px) in iconSpecs {
    try writePNG(sourceImage: sourceImage, pixelSize: px, to: tempIconset.appendingPathComponent(filename))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tempIconset.path, "-o", icnsURL.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}

let attrs = try fm.attributesOfItem(atPath: icnsURL.path)
let bytes = (attrs[.size] as? NSNumber)?.intValue ?? 0
print("generated \(icnsURL.path) (\(bytes) bytes)")

if let previewPath {
    let previewURL = URL(fileURLWithPath: previewPath)
    try fm.createDirectory(at: previewURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try writePreviewSheet(sourceImage: sourceImage, to: previewURL)
}
