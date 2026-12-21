import SwiftUI

/// The controls accept a first click without activating Cue or taking editor focus.
@MainActor
final class DictationPanel {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func update(_ dictation: LiveDictation) {
        dismissal?.cancel()
        let idle = dictation.session.phase == .idle
        if idle && dictation.message == nil {
            hide()
            return
        }
        if panel == nil { show(dictation) }
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let width: CGFloat = idle ? 338 : 192
        let visible = screen.visibleFrame
        panel.ignoresMouseEvents = idle
        panel.setFrame(NSRect(x: visible.midX - width / 2, y: visible.minY + 20,
                              width: width, height: idle ? 64 : 52), display: true)
        panel.orderFrontRegardless()
        if idle {
            dismissal = Task {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { dictation.clearMessage() }
            }
        }
    }

    private func show(_ dictation: LiveDictation) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false, screen: screen)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = IndicatorHost(rootView: DictationIndicator(dictation: dictation))
        view.sizingOptions = []
        panel.contentView = view
        self.panel = panel
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private final class IndicatorHost: NSHostingView<DictationIndicator> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct DictationIndicator: View {
    let dictation: LiveDictation

    var body: some View {
        HStack(spacing: 9) {
            if dictation.session.phase != .idle {
                Button { dictation.send(.cancel) } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75)).frame(width: 26, height: 28)
                        .contentShape(Rectangle())
                }
                .help("Discard")
                .accessibilityLabel("Discard")
            }
            switch dictation.session.phase {
            case .recording(let id):
                if let start = dictation.startedAt {
                    TimelineView(.periodic(from: start, by: 0.04)) { context in
                        HStack(spacing: 9) {
                            HStack(spacing: 1) {
                                let peaks = dictation.waveform
                                ForEach(peaks.indices, id: \.self) { index in
                                    Capsule().frame(width: 2, height: 3 + 18 * peaks[index])
                                }
                            }
                            .accessibilityHidden(true)
                            let seconds = max(0, Int(context.date.timeIntervalSince(start)))
                            Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                                .monospacedDigit()
                        }
                    }
                    Button { dictation.stop(id) } label: {
                        RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 10, height: 10)
                            .frame(width: 24, height: 24).background(.red, in: Circle())
                    }
                    .help("Stop and transcribe")
                    .accessibilityLabel("Stop and transcribe")
                } else {
                    Text("Starting…")
                    ProgressView().controlSize(.small)
                }
            case .processing:
                Text("Transcribing…")
                ProgressView().controlSize(.small)
            case .idle:
                Text(dictation.message ?? "").lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(.leading, 6).padding(.trailing, 9)
        .frame(minHeight: 38)
        .background(Color(white: 0.1).opacity(0.97), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.16)))
        .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
