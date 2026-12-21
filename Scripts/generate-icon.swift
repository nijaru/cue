#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard let signal = NSImage(contentsOfFile: "Resources/Signal.svg") else {
    fatalError("Missing or unreadable Resources/Signal.svg")
}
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
    // Use the same vector artwork as the menu bar, at 116/164 of the tile.
    let padding = body.width * 24 / 164
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    signal.draw(in: body.insetBy(dx: padding, dy: padding))
    NSGraphicsContext.restoreGraphicsState()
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
