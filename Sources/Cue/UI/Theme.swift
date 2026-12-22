import AppKit
import SwiftUI

enum CueColor {
    static let cueRed = Color(red: 1.0, green: 0.27, blue: 0.23)
}

struct CueAppIcon: View {
    let size: CGFloat
    static let menuBar: NSImage = {
        guard let url = Bundle.main.url(forResource: "Signal", withExtension: "svg"),
              let mark = NSImage(contentsOf: url) else {
            return NSImage(systemSymbolName: "waveform", accessibilityDescription: "Cue")!
        }
        mark.size = NSSize(width: 18, height: 18)
        mark.isTemplate = true
        return mark
    }()

    static let menuBarWithUpdate: NSImage = {
        let signal = menuBar
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            signal.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 16, y: 13, width: 5, height: 5)).fill()
            return true
        }
        image.isTemplate = true
        return image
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
    func floatingCapsuleSurface() -> some View {
        let rim = LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.07), .white.opacity(0.12)],
                                 startPoint: .top, endPoint: .bottom)
        return background {
            if #available(macOS 26.0, *) {
                Capsule().fill(.black.opacity(0.72))
                    .glassEffect(.regular.tint(.black.opacity(0.4)), in: .capsule)
            } else {
                Capsule().fill(.black.opacity(0.76))
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
        .overlay(Capsule().strokeBorder(rim, lineWidth: 0.5).allowsHitTesting(false))
        .shadow(color: .black.opacity(0.24), radius: 6, y: 3)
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
