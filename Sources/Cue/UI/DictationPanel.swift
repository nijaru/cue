import Observation
import SwiftUI

/// A nonactivating panel keeps the destination editor focused, even on Stop.
@MainActor
final class DictationPanel {
    private var panel: NSPanel?
    private var dismissal: Task<Void, Never>?
    private let hover = PanelHover()

    func update(_ dictation: LiveDictation) {
        dismissal?.cancel()
        let idle = dictation.session.phase == .idle
        if idle && dictation.message == nil {
            hover.isHovering = false
            panel?.orderOut(nil)
            panel = nil
            return
        }
        guard let screen = panel?.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let compact = !idle || dictation.notice == .noSpeech
        let size = compact ? CGSize(width: 196, height: 68) : CGSize(width: 400, height: 84)
        let frame = NSRect(
            x: visible.midX - size.width / 2,
            y: visible.minY + 48 - size.height / 2,
            width: size.width,
            height: size.height
        )
        let window = panel ?? makePanel(frame, dictation: dictation)
        panel = window
        window.ignoresMouseEvents = idle
        if window.frame != frame { window.setFrame(frame, display: true) }
        window.orderFrontRegardless()
        if idle {
            let duration: Duration = compact ? .milliseconds(1500) : .seconds(3)
            dismissal = Task {
                try? await Task.sleep(for: duration)
                if !Task.isCancelled { dictation.clearMessage() }
            }
        }
    }

    private func makePanel(_ frame: NSRect, dictation: LiveDictation) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let view = IndicatorHost(
            rootView: DictationIndicator(dictation: dictation, hover: hover),
            hover: hover
        )
        view.sizingOptions = []
        panel.contentView = view
        return panel
    }
}

@MainActor
@Observable
private final class PanelHover {
    var isHovering = false
}

private final class IndicatorHost: NSHostingView<DictationIndicator> {
    private let hover: PanelHover
    private var hoverArea: NSTrackingArea?

    init(rootView: DictationIndicator, hover: PanelHover) {
        self.hover = hover
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @available(*, unavailable)
    required init(rootView: DictationIndicator) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // The editor, not Cue, remains key during dictation.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard hoverArea == nil else { return }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) { hover.isHovering = true }
    override func mouseExited(with event: NSEvent) { hover.isHovering = false }
}

private struct DictationIndicator: View {
    let dictation: LiveDictation
    let hover: PanelHover
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var expanded: Bool { hover.isHovering || voiceOver }

    var body: some View {
        if dictation.session.phase == .idle, case .message(let text) = dictation.notice {
            ToastPill(message: text)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            meter
                .floatingCapsuleSurface()
                .environment(\.colorScheme, .dark)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var meter: some View {
        ZStack {
            switch dictation.session.phase {
            case .recording(let id):
                TimelineView(.periodic(from: .now, by: reduceMotion ? 0.2 : 0.04)) { _ in
                    MeterPill(
                        state: dictation.ready ? .recording(dictation.waveform) : .starting(dictation.waveform),
                        expanded: expanded,
                        cancel: cancel,
                        stop: { dictation.stop(id) }
                    )
                }
            case .processing(let id):
                ProcessingPill(levels: dictation.finalWaveform, expanded: expanded, cancel: cancel)
                    .id(id)
            case .idle:
                if let message = dictation.message {
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 92, height: 30)
                }
            }
        }
    }

    private func cancel() { dictation.send(.cancel) }
}

/// Delay only the progress indicator, never the result or the no-speech notice.
private struct ProcessingPill: View {
    let levels: [Double]
    let expanded: Bool
    let cancel: () -> Void
    @State private var start = Date.now

    var body: some View {
        let progress = start.addingTimeInterval(0.2)
        let slow = start.addingTimeInterval(2)
        TimelineView(.explicit([start, progress, slow])) { tick in
            MeterPill(
                state: tick.date < progress ? .settling(levels) : .processing,
                expanded: expanded || tick.date >= slow,
                cancel: cancel
            )
        }
    }
}

private struct ToastPill: View {
    let message: String

    private var isClipboardNotice: Bool {
        message.localizedCaseInsensitiveContains("copied")
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isClipboardNotice ? "doc.on.clipboard" : "exclamationmark.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isClipboardNotice ? .white.opacity(0.85) : .orange)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .floatingCapsuleSurface()
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 16)
    }
}

private struct MeterPill: View {
    enum State {
        case starting([Double]), recording([Double]), settling([Double]), processing

        var label: String {
            switch self {
            case .starting: "Starting…"
            case .recording: "Recording"
            case .settling, .processing: "Transcribing…"
            }
        }
    }

    let state: State
    let expanded: Bool
    let cancel: () -> Void
    var stop: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            if expanded {
                Button(action: cancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(.white.opacity(0.13), in: Circle())
                }
                .help("Discard")
                .accessibilityLabel("Discard")
                .padding(.leading, 5)
            }

            Spacer(minLength: 0)

            Group {
                switch state {
                case .starting where expanded, .processing where expanded:
                    Text(state.label)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                case .starting(let levels), .recording(let levels), .settling(let levels):
                    WaveformBars(levels: levels, reduceMotion: reduceMotion)
                case .processing:
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.label)

            Spacer(minLength: 0)

            if expanded {
                if case .recording = state {
                    Button(action: stop) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .frame(width: 9, height: 9)
                            .frame(width: 26, height: 26)
                            .background(CueColor.cueRed, in: Circle())
                    }
                    .help("Stop and transcribe")
                    .accessibilityLabel("Stop and transcribe")
                    .padding(.trailing, 5)
                } else {
                    Color.clear.frame(width: 26, height: 1).padding(.trailing, 5)
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .frame(width: expanded ? 154 : 92, height: expanded ? 36 : 30)
        .animation(reduceMotion ? nil : .snappy(duration: 0.18, extraBounce: 0.05), value: expanded)
    }
}

private struct WaveformBars: View {
    let levels: [Double]
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(levels.indices, id: \.self) { index in
                let level = levels[index]
                let edgeWeight = edgeFade(index: index, count: levels.count)
                let height = 2.5 + 16.5 * level * edgeWeight
                Capsule()
                    .fill(.white.opacity((0.38 + 0.44 * min(1, level * 2.8)) * edgeWeight))
                    .frame(width: 2, height: height)
            }
        }
        .animation(reduceMotion ? nil : .linear(duration: 0.05), value: levels)
    }

    private func edgeFade(index: Int, count: Int) -> Double {
        guard count > 2 else { return 1 }
        let normalized = Double(index) / Double(count - 1)
        let distanceFromCenter = abs(normalized - 0.5) * 2
        return 0.65 + 0.35 * (1 - distanceFromCenter * distanceFromCenter)
    }
}
