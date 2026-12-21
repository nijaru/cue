import ApplicationServices
import AVFoundation
import CueCore
import SwiftUI

struct SetupStatus: Equatable {
    var microphone = false
    var accessibility = false
    var inputMonitoring = false
    var shortcutActive = false
    var modelInstalled = false
    var model = SpeechModel.nano
    var shortcutEnabled = true

    var needsPermissions: Bool { !microphone || !accessibility || needsInputMonitoring }
    var canRecord: Bool { microphone && modelInstalled }
    var shouldTryShortcut: Bool { shortcutEnabled && canRecord && (accessibility || inputMonitoring) }
    var needsInputMonitoring: Bool { shortcutEnabled && canRecord && !shortcutActive && !inputMonitoring }
}

@MainActor
final class Setup: NSObject, ObservableObject {
    enum Page {
        case general, dictation, models

        var height: CGFloat {
            switch self {
            case .dictation: 480
            case .models: 360
            case .general: 270
            }
        }
    }

    @Published var page = Page.general
    let modelOperation = ModelOperation()
    let dictation = LiveDictation(insertion: .system)
    private let panel = DictationPanel()
    private let feedback = RecordingFeedback()
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    private(set) lazy var monitor = ShortcutMonitor(dictation: dictation)
    @Published private(set) var status = SetupStatus()
    @Published private(set) var models = SpeechModel.available
    @Published var needsRepair: Set<SpeechModel> = []
    @Published var binding = ShortcutBinding.saved {
        didSet {
            ShortcutBinding.saved = binding
            monitor.reset()
            refresh()
        }
    }
    var editingShortcut = false { didSet { refresh() } }

    override init() {
        super.init()
        pressure.setEventHandler { Task { await Transcription.releaseModels() } }
        pressure.resume()
        NotificationCenter.default.addObserver(self, selector: #selector(terminate),
            name: NSApplication.willTerminateNotification, object: nil)
        observeDictation()
        refresh()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        for name in [NSApplication.didBecomeActiveNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
    }

    @objc private func terminate() {
        dictation.send(.cancel)
        feedback.stop()
    }

    // MenuBarExtra observes Setup, not changes inside its nested session.
    private func observeDictation() {
        withObservationTracking {
            _ = dictation.session.phase
            _ = dictation.startedAt
            _ = dictation.message
            _ = dictation.last
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeDictation()
                self.objectWillChange.send()
                if self.dictation.ready { self.feedback.start() } else { self.feedback.stop() }
                self.panel.update(self.dictation)
            }
        }
    }

    func warm(_ model: SpeechModel) {
        Task(priority: .utility) {
            do {
                try await Transcription.prewarm(model)
                needsRepair.remove(model)
            } catch CueError.invalidDownload {
                needsRepair.insert(model)
            } catch {
                // A transient runtime failure can be retried on the next take.
            }
        }
    }

    func pollPermissions() {
        let available = SpeechModel.available
        if available != models { models = available }
        if status.microphone != (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
            || status.accessibility != AXIsProcessTrusted()
            || status.inputMonitoring != CGPreflightListenEventAccess()
            || status.shortcutActive != monitor.enabled
            || status.model != SpeechModel.selected || status.modelInstalled != status.model.installed {
            refresh()
        }
    }

    @objc func refresh() {
        let available = SpeechModel.available
        if available != models { models = available }
        let model = SpeechModel.selected
        var next = SetupStatus(
            microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            accessibility: AXIsProcessTrusted(),
            inputMonitoring: CGPreflightListenEventAccess(),
            modelInstalled: model.installed, model: model,
            shortcutEnabled: binding != nil && !editingShortcut
        )
        // Accessibility can authorize the listen-only tap without a separate grant.
        if dictation.session.phase == .idle || !next.shortcutEnabled || !(next.accessibility || next.inputMonitoring) {
            monitor.setEnabled(next.shouldTryShortcut)
        }
        next.shortcutActive = monitor.enabled
        dictation.automaticInsertion = next.accessibility
            && (UserDefaults.standard.object(forKey: "automaticInsertion") as? Bool ?? true)
        if next.modelInstalled && (!status.modelInstalled || status.model != model) {
            warm(model)
        }
        if next != status { status = next }
    }
}

private struct MicrophonePicker: View {
    @AppStorage("microphoneUID") private var selection = ""
    @State private var devices: [AVCaptureDevice] = []

    var body: some View {
        Picker("Microphone", selection: $selection) {
            Text("Automatic").tag("")
            Divider()
            ForEach(devices, id: \.uniqueID) { device in
                Text(device.localizedName).tag(device.uniqueID)
            }
            if !selection.isEmpty && !devices.contains(where: { $0.uniqueID == selection }) {
                Text("Unavailable").tag(selection)
            }
        }
        .onAppear { devices = Microphone.devices() }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            devices = Microphone.devices()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            devices = Microphone.devices()
        }
    }
}

struct SetupSettings: View {
    @ObservedObject var setup: Setup
    let presence: AppPresence
    @AppStorage("automaticInsertion") private var automaticInsertion = true
    @State private var guide = PermissionGuide()
    @AppStorage("activation") private var activation = Activation.tap
    @AppStorage("doubleTap") private var doubleTap = true

    var body: some View {
        TabView(selection: $setup.page) {
            Tab("General", systemImage: "gearshape", value: Setup.Page.general) {
                Form { GeneralSettings(presence: presence) }.formStyle(.grouped)
            }
            Tab("Dictation", systemImage: "waveform", value: Setup.Page.dictation) {
                dictationSettings
            }
            Tab("Models", systemImage: "square.stack.3d.up", value: Setup.Page.models) {
                Form { ModelSettings(setup: setup) }.formStyle(.grouped)
            }
        }
        .frame(width: 490, height: setup.page.height)
        .onChange(of: setup.status) { guide.refresh(setup.status) }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)) { notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != getpid(), app.bundleIdentifier != "com.apple.systempreferences" else { return }
            guide.dismiss()
        }
        .onChange(of: automaticInsertion) { setup.refresh() }
        .onChange(of: activation) { setup.monitor.reset() }
        .onChange(of: doubleTap) { setup.monitor.reset() }
        // System Settings grants access asynchronously, often while Cue is inactive.
        .task {
            while !Task.isCancelled {
                setup.pollPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var dictationSettings: some View {
        Form {
            if setup.status.needsPermissions {
                Section {
                    if !setup.status.microphone {
                        permission("Microphone", purpose: "Record dictation", action: requestMicrophone)
                    }
                    if !setup.status.accessibility {
                        permission("Accessibility", purpose: "Insert text automatically") {
                            guide.open(.accessibility)
                        }
                    }
                    if setup.status.needsInputMonitoring {
                        permission("Input Monitoring", purpose: "Use the shortcut in other apps") {
                            guide.open(.inputMonitoring)
                        }
                    }
                } header: {
                    Label("Permissions", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.primary, .orange)
                }
            }
            Section("Dictation") {
                ShortcutRecorder(setup: setup)
                if setup.binding != nil {
                    if setup.status.shouldTryShortcut && !setup.status.shortcutActive && !setup.status.needsInputMonitoring {
                        Text("Reopen Cue to activate the shortcut.").foregroundStyle(.secondary)
                    }
                    Picker("Activation", selection: $activation) {
                        ForEach(Activation.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(setup.dictation.session.phase != .idle)
                    if activation.allowsTap {
                        Toggle("Double-tap", isOn: $doubleTap)
                            .disabled(setup.dictation.session.phase != .idle)
                    }
                }
                if setup.status.accessibility {
                    Toggle("Auto-insert", isOn: $automaticInsertion)
                        .disabled(setup.dictation.session.phase != .idle)
                        .help("Insert at the cursor. When off, copy to the clipboard instead.")
                }
            }
            Section("Recording") {
                if setup.status.microphone { MicrophonePicker() }
                FeedbackSettings()
            }
        }
        .formStyle(.grouped)
        .onDisappear { guide.dismiss() }
    }

    private func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else { return }
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                setup.refresh()
            }
        } else {
            openPrivacy("Microphone")
        }
    }

    private func permission(_ name: String, purpose: String, action: @escaping () -> Void) -> some View {
        LabeledContent {
            Button("Allow…", action: action).accessibilityLabel("Allow \(name)")
        } label: {
            Text(name)
            Text(purpose)
        }
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
