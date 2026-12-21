@preconcurrency import ApplicationServices
import AVFoundation
import CueCore
import SwiftUI

struct SetupStatus: Equatable {
    var microphone = false
    var accessibility = false
    var inputMonitoring = false
    var shortcutActive = false
    var modelInstalled = false
    var shortcutEnabled = true

    var canRecord: Bool { microphone && modelInstalled }
    var needsSetup: Bool { !canRecord || !accessibility || (shortcutEnabled && !shortcutActive) }
}

@MainActor
final class Setup: NSObject, ObservableObject {
    let dictation = LiveDictation(insertion: TextInsertion(focused: TextInsertion.systemFocus), recognize: { samples in
        let preference = UserDefaults.standard.string(forKey: "transcriptMode")
        let mode = preference.flatMap(TranscriptMode.init(rawValue:)) ?? .clean
        return try await Transcription.transcribe(samples: samples, mode: mode)
    })
    private let panel = DictationPanel()
    private(set) lazy var monitor = ShortcutMonitor(dictation: dictation)
    @Published private(set) var status = SetupStatus()

    override init() {
        super.init()
        panel.observe(dictation)
        refresh()
        for name in [NSApplication.didBecomeActiveNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
    }

    @objc func refresh() {
        let input = CGPreflightListenEventAccess()
        let enabled = UserDefaults.standard.object(forKey: "shortcutEnabled") as? Bool ?? true
        let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        let installed = (try? Transcription.requireModel()) != nil
        if dictation.session.phase == .idle || !enabled || !input {
            monitor.setEnabled(enabled && input && microphone && installed)
        }
        let next = SetupStatus(microphone: microphone, accessibility: AXIsProcessTrusted(),
                               inputMonitoring: input, shortcutActive: monitor.enabled,
                               modelInstalled: installed, shortcutEnabled: enabled)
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
    @AppStorage("shortcutEnabled") private var shortcutEnabled = true
    @AppStorage("transcriptMode") private var mode = TranscriptMode.clean
    @AppStorage("activation") private var activation = Activation.tap
    @AppStorage("doubleTap") private var doubleTap = true
    @State private var downloading = false
    @State private var downloadError: String?

    var body: some View {
        Form {
            Section("Permissions") {
                permission("Microphone", granted: setup.status.microphone) {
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
                permission("Accessibility", granted: setup.status.accessibility) {
                    let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                    _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
                }
                if shortcutEnabled {
                    permission("Input Monitoring", granted: setup.status.inputMonitoring) {
                        if !CGRequestListenEventAccess() { openPrivacy("ListenEvent") }
                        setup.refresh()
                    }
                    if setup.status.canRecord && setup.status.inputMonitoring && !setup.status.shortcutActive {
                        Text("Reopen Cue to activate the shortcut.").foregroundStyle(.secondary)
                    }
                }
            }
            Section("Dictation") {
                if setup.status.microphone { MicrophonePicker() }
                LabeledContent {
                    if setup.status.modelInstalled {
                        Text("\(Nano.downloadBytes / 1_000_000) MB").foregroundStyle(.secondary)
                    } else if downloading {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Download · \(Nano.downloadBytes / 1_000_000) MB") { download() }
                    }
                } label: {
                    Text("Cohere Transcribe 2 Nano")
                    Text("English · On device")
                }
                Picker("Transcription", selection: $mode) {
                    Text("Clean").tag(TranscriptMode.clean)
                    Text("Verbatim").tag(TranscriptMode.verbatim)
                }
                .pickerStyle(.segmented)
                if let downloadError { Text(downloadError).foregroundStyle(.secondary) }
            }
            Section("Shortcut") {
                Toggle("Right ⌘", isOn: $shortcutEnabled)
                if shortcutEnabled {
                    Picker("Activation", selection: $activation) {
                        ForEach(Activation.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    if activation.allowsTap { Toggle("Double-tap", isOn: $doubleTap) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 540)
        .onChange(of: shortcutEnabled) { setup.refresh() }
        .onChange(of: activation) { setup.monitor.reset() }
        .onChange(of: doubleTap) { setup.monitor.reset() }
        // System Settings grants access asynchronously, often while Cue is inactive.
        .task {
            while !Task.isCancelled {
                setup.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var checkmark: some View {
        Image(systemName: "checkmark").foregroundStyle(.green).accessibilityLabel("Ready")
    }

    private func permission(_ name: String, granted: Bool, request: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            if granted { checkmark } else { Button("Allow…", action: request) }
        }
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    private func download() {
        downloading = true
        downloadError = nil
        Task {
            do { try await Nano.install() } catch { downloadError = error.localizedDescription }
            downloading = false
            setup.refresh()
        }
    }
}
