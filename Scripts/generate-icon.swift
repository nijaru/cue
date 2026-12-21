#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders the Cue macOS app icon at all iconset resolutions and compiles AppIcon.icns.
func renderIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Standard macOS icon grid: 824/1024 body centered inside 1024 canvas.
    let inset = s * (100.0 / 1024.0)
    let body = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = body.width * 0.2237
    let squircle = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Subtle ambient drop shadow under the icon body.
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.016),
        blur: s * 0.032,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip to squircle for background gradients and rim.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // Studio obsidian vertical gradient.
    let bgColors = [
        CGColor(srgbRed: 0.145, green: 0.155, blue: 0.185, alpha: 1.0),
        CGColor(srgbRed: 0.075, green: 0.080, blue: 0.100, alpha: 1.0),
        CGColor(srgbRed: 0.048, green: 0.052, blue: 0.068, alpha: 1.0),
    ] as CFArray
    let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: body.midX, y: body.maxY),
        end: CGPoint(x: body.midX, y: body.minY),
        options: []
    )

    // Soft studio top radial sheen.
    let sheenColors = [
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.09),
        CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.0),
    ] as CFArray
    let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        sheenGradient,
        startCenter: CGPoint(x: body.midX, y: body.maxY - body.height * 0.08),
        startRadius: 0,
        endCenter: CGPoint(x: body.midX, y: body.maxY - body.height * 0.12),
        endRadius: body.width * 0.65,
        options: []
    )

    // Subtle warm glow behind the cue dot.
    let dotCenter = CGPoint(x: body.midX + body.width * 0.235, y: body.midY + body.height * 0.215)
    let glowColors = [
        CGColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 0.22),
        CGColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 0.0),
    ] as CFArray
    let glowGradient = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glowGradient,
        startCenter: dotCenter,
        startRadius: 0,
        endCenter: dotCenter,
        endRadius: body.width * 0.26,
        options: []
    )

    // Precision 5-bar symmetric audio waveform.
    let heights: [CGFloat] = [0.22, 0.44, 0.64, 0.44, 0.22]
    let barWidth = body.width * 0.074
    let barGap = body.width * 0.056
    let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * barGap
    let startX = body.midX - totalWidth / 2
    let barColors = [
        CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.98),
        CGColor(srgbRed: 0.82, green: 0.85, blue: 0.91, alpha: 0.92),
    ] as CFArray
    let barGradient = CGGradient(colorsSpace: colorSpace, colors: barColors, locations: [0.0, 1.0])!

    for (index, ratio) in heights.enumerated() {
        let barHeight = body.height * ratio
        let x = startX + CGFloat(index) * (barWidth + barGap)
        let y = body.midY - barHeight / 2
        let rect = CGRect(x: x, y: y, width: barWidth, height: barHeight)
        let pill = CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -s * 0.008),
            blur: s * 0.02,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45)
        )
        ctx.addPath(pill)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(pill)
        ctx.clip()
        ctx.drawLinearGradient(
            barGradient,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
        ctx.restoreGState()
    }

    // Restrained studio cue/record indicator dot (vermilion).
    let dotRadius = body.width * 0.056
    let dotRect = CGRect(
        x: dotCenter.x - dotRadius,
        y: dotCenter.y - dotRadius,
        width: dotRadius * 2,
        height: dotRadius * 2
    )
    let dotPath = CGPath(ellipseIn: dotRect, transform: nil)
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.004),
        blur: s * 0.015,
        color: CGColor(srgbRed: 1.0, green: 0.25, blue: 0.20, alpha: 0.5)
    )
    ctx.addPath(dotPath)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 0.27, blue: 0.23, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(dotPath)
    ctx.clip()
    let dotColors = [
        CGColor(srgbRed: 1.0, green: 0.44, blue: 0.38, alpha: 1.0),
        CGColor(srgbRed: 0.94, green: 0.22, blue: 0.19, alpha: 1.0),
    ] as CFArray
    let dotGradient = CGGradient(colorsSpace: colorSpace, colors: dotColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        dotGradient,
        start: CGPoint(x: dotRect.midX, y: dotRect.maxY),
        end: CGPoint(x: dotRect.midX, y: dotRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Crisp inner rim highlight.
    let rimInset = max(1.0, s * 0.0025)
    let rimRect = body.insetBy(dx: rimInset, dy: rimInset)
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: radius - rimInset, cornerHeight: radius - rimInset, transform: nil)
    ctx.addPath(rimPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.0, s * 0.003))
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "CueIcon", code: 1)
    }
    try data.write(to: url)
}

let fm = FileManager.default
let root = URL(fileURLWithPath: fm.currentDirectoryPath)
let temp = fm.temporaryDirectory.appendingPathComponent("CueIcon-\(UUID().uuidString).iconset")
try fm.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: temp) }

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
    try writePNG(renderIcon(size: px), to: temp.appendingPathComponent(name))
}

let output = root.appendingPathComponent("Resources/AppIcon.icns")
try fm.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", temp.path, "-o", output.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    exit(1)
}

if CommandLine.arguments.contains("--preview") {
    let preview = URL(fileURLWithPath: "/tmp/cue-icon-preview.png")
    try writePNG(renderIcon(size: 512), to: preview)
    print("Wrote preview to \(preview.path)")
}
print("Generated \(output.path)")
