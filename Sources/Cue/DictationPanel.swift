import SwiftUI

/// A passive recording indicator: never become the editor or consume input.
@MainActor
final class DictationPanel {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func observe(_ dictation: LiveDictation) {
        let (phase, message) = withObservationTracking {
            (dictation.session.phase, dictation.message)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe(dictation) }
        }
        dismissal?.cancel()
        if phase == .idle && message == nil {
            hide()
            return
        }
        if panel == nil { show(dictation) }
        if phase == .idle {
            dismissal = Task {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { hide() }
            }
        }
    }

    private func show(_ dictation: LiveDictation) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frame = screen.visibleFrame
        let rect = NSRect(x: frame.midX - 170, y: frame.minY + 28, width: 340, height: 68)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: DictationIndicator(dictation: dictation))
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct DictationIndicator: View {
    let dictation: LiveDictation

    var body: some View {
        HStack(spacing: 10) {
            switch dictation.session.phase {
            case .recording:
                if let start = dictation.startedAt {
                    Circle().fill(.red).frame(width: 9, height: 9)
                    TimelineView(.periodic(from: start, by: 0.08)) { context in
                        let seconds = max(0, Int(context.date.timeIntervalSince(start)))
                        let level = dictation.level
                        HStack(spacing: 3) {
                            ForEach(0..<10, id: \.self) { i in
                                Capsule().opacity(Double(i) < level * 10 ? 1 : 0.2)
                                    .frame(width: 3, height: 14)
                            }
                        }
                        .accessibilityHidden(true)
                        Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                            .monospacedDigit()
                    }
                } else {
                    ProgressView().controlSize(.small)
                    Text("Starting…")
                }
            case .processing:
                ProgressView().controlSize(.small)
                Text("Transcribing…")
            case .idle:
                Text(dictation.message ?? "").lineLimit(2).multilineTextAlignment(.center)
            }
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
