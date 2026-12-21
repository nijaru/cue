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
            let center = NSPoint(x: 7.5, y: 9)
            let outerRadius: CGFloat = 6.5
            let innerRadius: CGFloat = 2.5
            let shell = NSBezierPath()
            shell.appendArc(withCenter: center, radius: outerRadius, startAngle: 51, endAngle: 309)
            shell.appendArc(withCenter: center, radius: innerRadius, startAngle: 298, endAngle: 62, clockwise: true)
            shell.close()
            NSColor.black.setFill()
            shell.fill()

            let pulse = NSBezierPath()
            pulse.lineCapStyle = .round
            let mid = center.x + (innerRadius + outerRadius) / 2
            let spacing: CGFloat = 4
            for (index, height) in [CGFloat(2.15), 8, 1.9].enumerated() {
                let x = mid + CGFloat(index - 1) * spacing
                pulse.move(to: NSPoint(x: x, y: 9 - height / 2))
                pulse.line(to: NSPoint(x: x, y: 9 + height / 2))
            }
            // The template has no accent color, so separate the peak with negative space.
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            context.setBlendMode(.clear)
            pulse.lineWidth = 3.8
            pulse.stroke()
            context.restoreGState()
            NSColor.black.setStroke()
            pulse.lineWidth = 2.1
            pulse.stroke()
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
