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
        let view = NSHostingView(rootView: PermissionCard { [weak self] in
            self?.dismiss()
        })
        let frame = screen.visibleFrame
        let anchor = window ?? frame.insetBy(dx: frame.width * 0.24, dy: 0)
        let rect = Self.placement(size: view.fittingSize, window: anchor, screen: frame)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.orderFrontRegardless()
        self.panel = panel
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
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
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
    func makeNSView(context: Context) -> AppIcon { AppIcon() }
    func updateNSView(_ view: AppIcon, context: Context) {}
}

private final class AppIcon: NSImageView, NSDraggingSource {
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
        // System Settings expects a file URL, not a SwiftUI image or a promised copy.
        let item = NSDraggingItem(pasteboardWriter: bundle as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
}
