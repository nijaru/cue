import SwiftUI

/// Keep the actual running app within reach when System Settings covers Cue.
@MainActor
final class PermissionGuide {
    enum Permission: String {
        case accessibility = "Accessibility"
        case inputMonitoring = "Input Monitoring"

        var pane: String { self == .accessibility ? "Accessibility" : "ListenEvent" }

        func needed(for status: SetupStatus) -> Bool {
            switch self {
            case .accessibility: !status.accessibility
            case .inputMonitoring: status.needsInputMonitoring
            }
        }
    }

    private var panel: NSPanel?
    private var permission: Permission?

    func open(_ permission: Permission) {
        dismiss()
        guard let screen = NSScreen.main,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(permission.pane)"),
              NSWorkspace.shared.open(url) else { return }
        self.permission = permission
        let view = NSHostingView(rootView: PermissionCard(permission: permission) { [weak self] in
            self?.dismiss()
        })
        let frame = screen.visibleFrame
        let size = view.fittingSize
        let rect = NSRect(x: frame.minX + 24, y: frame.midY - size.height / 2,
                          width: size.width, height: size.height)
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
        if let permission, !permission.needed(for: status) { dismiss() }
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
        permission = nil
    }
}

private struct PermissionCard: View {
    let permission: PermissionGuide.Permission
    let close: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(permission.rawValue)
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
            Text("Drag Cue into the list, then turn it on.")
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
