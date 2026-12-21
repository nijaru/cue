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
        let size = idle ? CGSize(width: 360, height: 88) : CGSize(width: 166, height: 54)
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
    private var hoverArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The editor, not Cue, remains key during dictation.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { rootView.hovering = true }
    override func mouseExited(with event: NSEvent) { rootView.hovering = false }
}

private struct DictationIndicator: View {
    let dictation: LiveDictation

    var hovering = false
    @State private var slow = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        Group {
            switch dictation.session.phase {
            case .recording(let id):
                if dictation.ready {
                    TimelineView(.periodic(from: .now, by: 0.04)) { _ in
                        Meter(state: .recording(dictation.waveform), expanded: hovering || voiceOver,
                              cancel: cancel, stop: { dictation.stop(id) })
                    }
                } else {
                    Meter(state: .starting, expanded: hovering || voiceOver, cancel: cancel)
                }
            case .processing:
                Meter(state: .processing, expanded: slow || hovering || voiceOver, cancel: cancel)
                    .task(id: dictation.session.phase) {
                        slow = false
                        try? await Task.sleep(for: .seconds(2))
                        if !Task.isCancelled { slow = true }
                    }
            case .idle:
                if let message = dictation.message {
                    Text(message)
                        .font(.system(size: 13)).foregroundStyle(.white)
                        .lineLimit(3).multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 19))
                        .padding(.horizontal, 12)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cancel() { dictation.send(.cancel) }
}

private struct Meter: View {
    enum State {
        case starting, recording([Double]), processing

        var label: String {
            switch self {
            case .starting: "Starting…"
            case .recording: "Recording"
            case .processing: "Transcribing…"
            }
        }
    }

    let state: State
    let expanded: Bool
    let cancel: () -> Void
    var stop: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isRecording: Bool {
        if case .recording = state { return true }
        return false
    }

    var body: some View {
        HStack(spacing: 0) {
            if expanded {
                Button(action: cancel) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                        .frame(width: 26, height: 26).background(.white.opacity(0.11), in: Circle())
                }
                .help("Discard").accessibilityLabel("Discard")
            }
            Group {
                switch state {
                case .recording(let levels):
                    HStack(spacing: 1.5) {
                        ForEach(levels.indices, id: \.self) { i in
                            Capsule().frame(width: 2, height: 2 + 17 * levels[i])
                                .opacity(0.48 + 0.52 * min(1, levels[i] * 3))
                        }
                    }
                    .animation(reduceMotion ? nil : .linear(duration: 0.055), value: levels)
                case .starting where expanded, .processing where expanded:
                    Text(state.label).font(.system(size: 12, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.85)
                case .starting:
                    Image(systemName: "mic").font(.system(size: 13))
                        .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                case .processing:
                    Image(systemName: "ellipsis").font(.system(size: 18))
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
                }
            }
            .frame(width: expanded && !isRecording ? 108 : 82)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.label)
            if expanded {
                if case .recording = state {
                    Button(action: stop) {
                        RoundedRectangle(cornerRadius: 2).frame(width: 10, height: 10)
                            .frame(width: 26, height: 26)
                            .background(Color(red: 0.98, green: 0.27, blue: 0.25), in: Circle())
                    }
                    .help("Stop and transcribe").accessibilityLabel("Stop and transcribe")
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(width: expanded ? 142 : 90, height: expanded ? 34 : 28)
        .background(.black.opacity(0.48), in: Capsule())
        .background(.regularMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
        .overlay(Capsule().strokeBorder(.white.opacity(0.17)))
        .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: expanded)
    }
}
