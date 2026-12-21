import SwiftUI

/// Keep the actual running app within reach when System Settings covers Cue.
@MainActor
final class PermissionGuide {
    private var panel: NSPanel?
    private var positioning: Task<Void, Never>?

    func open() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
              NSWorkspace.shared.open(url) else { return }
        show()
    }

    func show() {
        guard panel == nil, positioning == nil else { return }
        // System Settings may still be launching or animating onto another display.
        positioning = Task { [weak self] in
            defer { if !Task.isCancelled { self?.positioning = nil } }
            for _ in 0..<15 {
                guard !Task.isCancelled else { return }
                if let window = Self.settingsWindow() {
                    self?.present(beside: window)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !Task.isCancelled { self?.present(beside: nil) }
        }
    }

    private static func settingsWindow() -> CGRect? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .first(where: \.isActive)?.processIdentifier,
              let top = NSScreen.screens.first?.frame.maxY,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        // Only window geometry is needed, not screen contents or Accessibility access.
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == pid {
            guard window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  var rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 400, rect.height > 300 else { continue }
            rect.origin.y = top - rect.maxY
            return rect
        }
        return nil
    }

    nonisolated static func placement(size: CGSize, window: CGRect, screen: CGRect) -> CGRect {
        let right = window.maxX + 4
        let left = window.minX - size.width - 4
        // On a narrow display overlap the sidebar rather than the permission list.
        let x = right + size.width <= screen.maxX ? right : max(screen.minX, left)
        let y = min(max(screen.minY, window.midY - size.height / 2), screen.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private func present(beside window: CGRect?) {
        let target = window.flatMap { rect in
            NSScreen.screens.first { $0.frame.contains(CGPoint(x: rect.midX, y: rect.midY)) }
        }
        guard let screen = target ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let anchor = window ?? frame.insetBy(dx: frame.width * 0.24, dy: 0)
        let panel = Self.makePanel { [weak self] in self?.dismiss() }
        panel.setFrame(Self.placement(size: panel.frame.size, window: anchor, screen: frame), display: false)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    static func makePanel(close: @escaping () -> Void) -> NSPanel {
        let view = NSHostingView(rootView: PermissionCard(close: close))
        let rect = NSRect(origin: .zero, size: view.fittingSize)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return panel
    }

    func refresh(_ status: SetupStatus) {
        if status.accessibility { dismiss() }
    }

    func dismiss() {
        positioning?.cancel()
        positioning = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct PermissionCard: View {
    let close: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("Accessibility")
                    .font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark.circle.fill", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            AppDragSource()
                .frame(width: 68, height: 68)
            Text("Turn on Cue. If it’s missing, drag this icon into the list.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(width: 224)
        .floatingCardSurface(cornerRadius: 18)
        .padding(16)
    }
}

private struct AppDragSource: NSViewRepresentable {
    func makeNSView(context: Context) -> PermissionDragIcon { PermissionDragIcon() }
    func updateNSView(_ view: PermissionDragIcon, context: Context) {}
}

final class PermissionDragIcon: NSImageView, NSDraggingSource {
    private var press: NSEvent?
    private let bundle = Bundle.main.bundleURL

    init() {
        super.init(frame: .zero)
        image = NSWorkspace.shared.icon(forFile: bundle.path)
        imageScaling = .scaleProportionallyUpOrDown
        setAccessibilityLabel("Cue application")
    }

    required init?(coder: NSCoder) { nil }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with event: NSEvent) {
        press = event
    }

    override func mouseUp(with event: NSEvent) { press = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let start = press.locationInWindow
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return }
        self.press = nil

        // System Settings expects a file URL, not a SwiftUI image or a promised copy.
        let item = NSDraggingItem(pasteboardWriter: bundle as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: press, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
