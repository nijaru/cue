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

    // Clip the background to the icon body.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    ctx.translateBy(x: inset, y: inset)
    ctx.scaleBy(x: body.width, y: body.height)
    let background = CGGradient(colorsSpace: colorSpace, colors: [
        CGColor(srgbRed: 0.28, green: 0.29, blue: 0.52, alpha: 1),
        CGColor(srgbRed: 0.105, green: 0.105, blue: 0.22, alpha: 1),
        CGColor(srgbRed: 0.042, green: 0.04, blue: 0.105, alpha: 1),
    ] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: 0.24, y: 1), end: CGPoint(x: 0.7, y: 0),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // The first beat sits between the ends of a sound wave. At 16 px,
    // align the beats to pixel centers so their gaps survive rasterization.
    let small = size == 16
    ctx.setLineCap(.round)
    ctx.setLineWidth(small ? 0.125 : 0.11)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
    ctx.move(to: CGPoint(x: 0.418, y: 0.785))
    ctx.addCurve(to: CGPoint(x: 0.418, y: 0.215),
                 control1: CGPoint(x: 0.114, y: 0.688),
                 control2: CGPoint(x: 0.114, y: 0.312))
    ctx.strokePath()

    func beat(_ x: CGFloat, amplitude: CGFloat, width: CGFloat) {
        let center = small ? (floor(x * body.width + inset) + 0.5 - inset) / body.width : x
        ctx.setLineWidth(width)
        ctx.move(to: CGPoint(x: center, y: 0.5 - amplitude))
        ctx.addLine(to: CGPoint(x: center, y: 0.5 + amplitude))
        ctx.strokePath()
    }
    beat(0.418, amplitude: small ? 0.048 : 0.068, width: 0.099)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0.38, blue: 0.32, alpha: 1))
    beat(0.615, amplitude: 0.162, width: 0.111)
    beat(0.81, amplitude: 0.039, width: 0.099)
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
