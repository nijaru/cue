import AppKit
import SwiftUI

enum CueColor {
    static let cueRed = Color(red: 1.0, green: 0.27, blue: 0.23)
}

/// Renders the bundled Cue app icon, falling back to a matching vector mark in unbundled runs.
struct CueAppIcon: View {
    var size: CGFloat = 48

    private var hasBundledIcon: Bool {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") != nil
    }

    var body: some View {
        if hasBundledIcon, let icon = NSApp.applicationIconImage {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            CueVectorMark(size: size)
        }
    }
}

private struct CueVectorMark: View {
    let size: CGFloat
    private let bars: [CGFloat] = [0.22, 0.44, 0.64, 0.44, 0.22]

    var body: some View {
        let corner = size * 0.224
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.145, green: 0.155, blue: 0.185),
                            Color(red: 0.055, green: 0.060, blue: 0.075),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            HStack(spacing: size * 0.052) {
                ForEach(bars.indices, id: \.self) { index in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [.white, Color(white: 0.85)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: size * 0.072, height: size * bars[index])
                }
            }
            Circle()
                .fill(CueColor.cueRed)
                .frame(width: size * 0.11, height: size * 0.11)
                .offset(x: size * 0.23, y: -size * 0.21)
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.24), radius: size * 0.08, y: size * 0.04)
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
