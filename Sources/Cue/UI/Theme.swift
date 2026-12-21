import AppKit
import SwiftUI

enum CueColor {
    static let cueRed = Color(red: 1.0, green: 0.27, blue: 0.23)
}

struct CueAppIcon: View {
    let size: CGFloat
    // Draw at menu-bar scale rather than reducing the square Dock artwork.
    static let menuBar: NSImage = {
        let mark = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let path = NSBezierPath()
            NSColor.black.setStroke()
            let center = NSPoint(x: 8, y: 9)
            path.appendArc(withCenter: center, radius: 7.6, startAngle: 45, endAngle: 315)
            path.curve(to: NSPoint(x: 8, y: 5), controlPoint1: NSPoint(x: 11, y: 5),
                       controlPoint2: NSPoint(x: 10, y: 5))
            path.appendArc(withCenter: center, radius: 4, startAngle: 270, endAngle: 90, clockwise: true)
            path.curve(to: NSPoint(x: 13.37, y: 14.37), controlPoint1: NSPoint(x: 10, y: 13),
                       controlPoint2: NSPoint(x: 11, y: 13))
            path.close()
            NSColor.black.setFill()
            path.fill()
            path.removeAllPoints()
            path.lineWidth = 1.7
            path.lineCapStyle = .round
            for (x, height): (CGFloat, CGFloat) in [(7.5, 1.2), (11.5, 2.8), (15.5, 0.6)] {
                path.move(to: NSPoint(x: x, y: 9 - height / 2))
                path.line(to: NSPoint(x: x, y: 9 + height / 2))
            }
            path.stroke()
            return true
        }
        mark.isTemplate = true
        return mark
    }()

    static let image = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap { NSImage(contentsOf: $0) }

    var body: some View {
        Group {
            if let image = Self.image {
                Image(nsImage: image).resizable()
            } else {
                Image(systemName: "waveform").resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
    }
}

struct StatusBadge: View {
    let title: String
    var tint: Color = .secondary

    var body: some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

extension View {
    @ViewBuilder
    func floatingCapsuleSurface() -> some View {
        if #available(macOS 26.0, *) {
            self
                .background(.black.opacity(0.52), in: Capsule())
                .glassEffect(.regular.tint(.black.opacity(0.35)), in: .capsule)
                .shadow(color: .black.opacity(0.26), radius: 10, y: 4)
        } else {
            self
                .background(.black.opacity(0.56), in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        }
    }

    @ViewBuilder
    func floatingCardSurface(cornerRadius: CGFloat = 16) -> some View {
        if #available(macOS 26.0, *) {
            self
                .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        } else {
            self
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.primary.opacity(0.12), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.22), radius: 14, y: 6)
        }
    }
}
