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
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // A graphite surface with a narrow highlight along the top edge.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    func shade(_ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)!
        ctx.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    shade([CGColor(gray: 0.19, alpha: 1), CGColor(gray: 0.065, alpha: 1), CGColor(gray: 0.015, alpha: 1)],
          from: CGPoint(x: inset, y: body.maxY), to: CGPoint(x: body.midX, y: inset))
    ctx.addPath(squircle)
    ctx.setLineWidth(body.width * 0.009)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.14))
    ctx.strokePath()
    ctx.translateBy(x: inset, y: inset)
    ctx.scaleBy(x: body.width, y: body.height)

    let small = size <= 32
    let center = CGPoint(x: 0.46, y: 0.5)
    let angle = CGFloat(small ? 47 : 43) * .pi / 180
    let tip = CGPoint(x: center.x + 0.358 * cos(angle), y: 0.5 + 0.358 * sin(angle))
    ctx.addArc(center: center, radius: 0.358, startAngle: angle, endAngle: 2 * .pi - angle, clockwise: false)
    ctx.addCurve(to: CGPoint(x: 0.46, y: 0.313), control1: CGPoint(x: 0.62, y: 0.31), control2: CGPoint(x: 0.55, y: 0.313))
    ctx.addArc(center: CGPoint(x: 0.46, y: 0.5), radius: 0.187, startAngle: -.pi / 2, endAngle: -.pi * 1.5, clockwise: true)
    ctx.addCurve(to: tip, control1: CGPoint(x: 0.55, y: 0.687), control2: CGPoint(x: 0.62, y: 0.69))
    ctx.closePath()
    ctx.saveGState()
    ctx.clip()
    // Cut a concentric echo through the shell, tapering to the perimeter.
    // At favicon scale leave it solid rather than drawing a subpixel gap.
    if !small {
        let echo = CGMutablePath()
        echo.addRect(CGRect(x: 0, y: 0, width: 1, height: 1))
        echo.addEllipse(in: CGRect(x: 0.169, y: 0.129, width: 0.742, height: 0.742))
        echo.addEllipse(in: CGRect(x: 0.211, y: 0.171, width: 0.658, height: 0.658))
        ctx.addPath(echo)
        ctx.clip(using: .evenOdd)
    }
    shade([CGColor(gray: 1, alpha: 1), CGColor(gray: 0.98, alpha: 1), CGColor(gray: 0.78, alpha: 1)],
          from: CGPoint(x: 0.38, y: 0.74), to: CGPoint(x: 0.605, y: 0.095))
    ctx.restoreGState()

    // Lean the pulse forward, keeping the last beat upright.
    for (x, height): (CGFloat, CGFloat) in [(0.431, 0.127), (0.616, 0.207), (0.801, 0.10)] {
        let width: CGFloat = 0.084
        ctx.saveGState()
        let lean: CGFloat = height < 0.11 || small ? 0 : 0.20
        ctx.translateBy(x: x, y: 0.5)
        ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: lean, d: 1, tx: 0, ty: 0))
        let bar = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        ctx.clip()
        shade([CGColor(srgbRed: 1, green: 0.43, blue: 0.31, alpha: 1), CGColor(srgbRed: 1, green: 0.16, blue: 0.19, alpha: 1)],
              from: CGPoint(x: 0, y: bar.maxY), to: CGPoint(x: 0, y: bar.minY))
        ctx.restoreGState()
    }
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
