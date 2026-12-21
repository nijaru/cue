import AVFoundation
import SwiftUI

struct DictationSettings: View {
    @Bindable var setup: Setup
    let guide: PermissionGuide
    @AppStorage("automaticInsertion") private var automaticInsertion = true
    @AppStorage("activation") private var activation = Activation.tap
    @AppStorage("doubleTap") private var doubleTap = true

    var body: some View {
        Form {
            if setup.status.needsPermissions {
                Section {
                    if !setup.status.microphone {
                        permissionRow("Microphone", purpose: "Record dictation", action: requestMicrophone)
                    }
                    if !setup.status.accessibility {
                        permissionRow("Accessibility", purpose: "Insert text automatically") {
                            guide.open(.accessibility)
                        }
                    }
                    if setup.status.needsInputMonitoring {
                        permissionRow("Input Monitoring", purpose: "Use the shortcut in other apps") {
                            guide.open(.inputMonitoring)
                        }
                    }
                } header: {
                    Label("Permissions", systemImage: "exclamationmark.triangle.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(.primary, .orange)
                }
            }

            Section("Shortcut") {
                ShortcutRecorder(setup: setup)

                if setup.binding != nil {
                    if setup.status.shouldTryShortcut && !setup.status.shortcutActive && !setup.status.needsInputMonitoring {
                        Label("Reopen Cue to activate the shortcut.", systemImage: "arrow.clockwise")
                            .font(.callout)
                            .foregroundStyle(.secondary)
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
            }

            if setup.status.accessibility {
                Section("Delivery") {
                    Toggle("Auto-insert", isOn: $automaticInsertion)
                        .disabled(setup.dictation.session.phase != .idle)
                        .help("Insert at the cursor. When off, copy to the clipboard instead.")
                }
            }

            Section("Recording") {
                if setup.status.microphone {
                    MicrophonePicker()
                }
                FeedbackSettings()
            }
        }
        .formStyle(.grouped)
        .onChange(of: automaticInsertion) { setup.refresh() }
        .onChange(of: activation) { setup.monitor.reset() }
        .onChange(of: doubleTap) { setup.monitor.reset() }
        .onDisappear { guide.dismiss() }
    }

    private func requestMicrophone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else { return }
            Task {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                setup.refresh()
            }
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    private func permissionRow(_ name: String, purpose: String, action: @escaping () -> Void) -> some View {
        LabeledContent {
            Button("Allow…", action: action)
                .controlSize(.small)
                .accessibilityLabel("Allow \(name)")
        } label: {
            Text(name)
            Text(purpose)
        }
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

private struct FeedbackSettings: View {
    @AppStorage("recordingOutput") private var mode = RecordingFeedback.Mode.unchanged
    @AppStorage("recordingDimLevel") private var level = 0.2
    @AppStorage("readySoundEnabled") private var startSound = RecordingFeedback.Preferences.saved().startSound

    var body: some View {
        Toggle("Lower volume", isOn: Binding(
            get: { mode != .unchanged },
            set: { mode = $0 ? (level == 0 ? .mute : .dim) : .unchanged }
        ))
        .help("Reduce system volume while recording.")

        if mode != .unchanged {
            LabeledContent("Lower to") {
                HStack(spacing: 8) {
                    Button("Mute", systemImage: mode == .mute ? "speaker.slash.fill" : "speaker.slash") {
                        mode = .mute
                        level = 0
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(mode == .mute ? Color.accentColor : .secondary)
                    .help("Mute")

                    Slider(value: Binding(
                        get: { mode == .mute ? 0 : level },
                        set: {
                            level = ($0 * 10).rounded() / 10
                            mode = level == 0 ? .mute : .dim
                        }
                    ), in: 0...1, step: 0.1)
                    .frame(maxWidth: 160)
                    .accessibilityLabel("Volume while recording")

                    Text(mode == .mute ? "Mute" : level.formatted(.percent.precision(.fractionLength(0))))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 40, alignment: .trailing)
                }
            }
        }

        Toggle("Start sound", isOn: $startSound)
            .help("Play a sound when the microphone is ready.")
            .onChange(of: startSound) {
                if startSound { ReadySound.play() }
            }
    }
}
