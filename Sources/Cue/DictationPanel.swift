import SwiftUI

/// A nonactivating panel keeps the destination editor focused, even on Stop.
@MainActor
final class DictationPanel {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?

    func update(_ dictation: LiveDictation) {
        dismissal?.cancel()
        let idle = dictation.session.phase == .idle
        if idle && dictation.message == nil {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let size = idle ? CGSize(width: 360, height: 88) : CGSize(width: 240, height: 76)
        let frame = NSRect(x: visible.midX - size.width / 2, y: visible.minY + 12,
                           width: size.width, height: size.height)
        let window = panel ?? makePanel(frame, dictation: dictation)
        panel = window
        window.ignoresMouseEvents = idle
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
        if idle {
            dismissal = Task {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { dictation.clearMessage() }
            }
        }
    }

    private func makePanel(_ frame: NSRect, dictation: LiveDictation) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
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
        return panel
    }
}

private final class IndicatorHost: NSHostingView<DictationIndicator> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct DictationIndicator: View {
    let dictation: LiveDictation

    var body: some View {
        switch dictation.session.phase {
        case .recording(let id):
            if let start = dictation.startedAt {
                TimelineView(.periodic(from: start, by: 0.04)) { context in
                    let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                    Meter(state: .recording(dictation.waveform, elapsed), cancel: cancel) { dictation.stop(id) }
                }
            } else {
                Meter(state: .starting, cancel: cancel)
            }
        case .processing:
            Meter(state: .processing, cancel: cancel)
        case .idle:
            if let message = dictation.message { Meter(state: .notice(message), cancel: {}) }
        }
    }

    private func cancel() { dictation.send(.cancel) }
}

private struct Meter: View {
    enum State {
        case starting, recording([Double], Int), processing, notice(String)
    }

    let state: State
    let cancel: () -> Void
    var stop: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if case .notice(let message) = state {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle").foregroundStyle(.white.opacity(0.72))
                    Text(message).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(spacing: 0) {
                    Button(action: cancel) {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                            .frame(width: 30, height: 30).background(.white.opacity(0.10), in: Circle())
                    }
                    .help("Discard").accessibilityLabel("Discard")
                    switch state {
                    case .recording(let levels, let elapsed):
                        HStack(spacing: 1.5) {
                            ForEach(levels.indices, id: \.self) { i in
                                Capsule().frame(width: 2, height: 3 + 21 * levels[i])
                                    .opacity(0.48 + 0.52 * min(1, levels[i] * 3))
                            }
                        }
                        .accessibilityHidden(true)
                        .frame(maxWidth: .infinity)
                        Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60))
                            .fontWeight(.medium).monospacedDigit().padding(.trailing, 12)
                        Button(action: stop) {
                            RoundedRectangle(cornerRadius: 2).frame(width: 11, height: 11)
                                .frame(width: 30, height: 30)
                                .background(Color(red: 0.98, green: 0.27, blue: 0.25), in: Circle())
                        }
                        .help("Stop and transcribe").accessibilityLabel("Stop and transcribe")
                    case .starting, .processing:
                        Text(status).frame(maxWidth: .infinity)
                        Image(systemName: "circle.dotted")
                            .symbolEffect(.rotate, options: .repeating, isActive: !reduceMotion)
                            .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white.opacity(0.72))
                            .frame(width: 30)
                    case .notice: EmptyView()
                    }
                }
                .padding(.horizontal, 7).frame(width: 208, height: 44)
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13, weight: .regular))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .background(Color(white: 0.105), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.white.opacity(0.16)))
        .shadow(color: .black.opacity(0.24), radius: 7, y: 3)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var status: String {
        if case .starting = state { return "Starting…" }
        return "Transcribing…"
    }
}
