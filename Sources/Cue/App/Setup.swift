import AppKit
import ApplicationServices
import AVFoundation
import CueCore
import Observation

struct SetupStatus: Equatable {
    var microphone = false
    var accessibility = false
    var inputMonitoring = false
    var shortcutActive = false
    var controlsActive = false
    var modelInstalled = false
    var model = SpeechModel.nano
    var shortcutEnabled = true

    var controlsUnavailable: Bool { canRecord && accessibility && !controlsActive }
    var needsPermissions: Bool { !microphone || !accessibility }
    var canRecord: Bool { microphone && modelInstalled }

    func shouldOfferSetup(hasLaunched: Bool) -> Bool {
        !hasLaunched && !canRecord
    }

    var shouldTryShortcut: Bool { shortcutEnabled && canRecord && (accessibility || inputMonitoring) }
}

@MainActor
@Observable
final class Setup: NSObject {
    enum Page: String, CaseIterable, Identifiable {
        case general, dictation, models

        var id: Self { self }

        var title: String {
            switch self {
            case .general: "General"
            case .dictation: "Dictation"
            case .models: "Models"
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .dictation: "waveform"
            case .models: "square.stack.3d.up"
            }
        }
    }

    var page = Page.general
    let modelOperation = ModelOperation()
    let cleanup = CleanupSettings()
    let dictation = LiveDictation(insertion: .system)
    @ObservationIgnored private let panel = DictationPanel()
    @ObservationIgnored private let feedback = RecordingFeedback()
    @ObservationIgnored private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
    @ObservationIgnored private(set) lazy var monitor = ShortcutMonitor(dictation: dictation)

    private(set) var status = SetupStatus()
    private(set) var models = SpeechModel.available
    private(set) var installedModels: [SpeechModel] = []
    private(set) var microphones: [AVCaptureDevice] = []
    var needsRepair: Set<SpeechModel> = []
    var binding = ShortcutBinding.saved {
        didSet {
            ShortcutBinding.saved = binding
            monitor.reset()
            refresh()
        }
    }
    var editingShortcut = false { didSet { refresh() } }

    let updates = Updates()

    override init() {
        super.init()
        dictation.cleanup = cleanup
        pressure.setEventHandler {
            Task { await Transcription.releaseModels() }
            Task { await Cleanup.shared.release() }
        }
        pressure.resume()
        observeDictation()
        refresh()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(refresh), name: name, object: nil)
            workspace.addObserver(self, selector: #selector(refreshMicrophones), name: name, object: nil)
        }
        for name in [NSApplication.didBecomeActiveNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshMicrophones), name: name, object: nil)
        }
    }

    @objc private func refreshMicrophones() {
        let next = Microphone.devices()
        // A reconnected device can keep its UID but have a new capture object.
        if !next.elementsEqual(microphones, by: { $0 === $1 }) {
            microphones = next
        }
    }

    func terminate() {
        monitor.setEnabled(false)
        dictation.finishPaste()
        modelOperation.task?.cancel()
        cleanup.task?.cancel()
        dictation.send(.cancel)
        feedback.stop()
    }

    // Drive side effects (recording audio feedback and the floating panel) from dictation state.
    private func observeDictation() {
        withObservationTracking {
            _ = dictation.session.phase
            _ = dictation.startedAt
            _ = dictation.message
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeDictation()
                if self.dictation.ready { self.feedback.start() } else { self.feedback.stop() }
                self.panel.update(self.dictation)
                // Permission changes during a take defer tap replacement until idle.
                if self.dictation.session.phase == .idle {
                    self.refresh()
                    self.updates.resumeIfIdle()
                }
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

    func download(_ model: SpeechModel) {
        let operation = modelOperation
        operation.run(model, setup: self) {
            try await model.install { fraction in
                Task { @MainActor in
                    if operation.pending == model { operation.progress = fraction }
                }
            }
            self.needsRepair.remove(model)
            if model == self.status.model && self.status.modelInstalled { self.warm(model) }
        }
    }

    func selectModel(_ model: SpeechModel) {
        guard model != status.model, modelOperation.task == nil, dictation.session.phase == .idle else { return }
        modelOperation.run(model, setup: self) {
            do {
                try await model.select()
            } catch {
                // The pool evicts the previous recognizer before loading a candidate.
                let active = SpeechModel.selected
                if active.installed { self.warm(active) }
                throw error
            }
        }
    }

    func pollPermissions() {
        if status.microphone != (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
            || status.accessibility != AXIsProcessTrusted()
            || status.inputMonitoring != CGPreflightListenEventAccess()
            || status.shortcutActive != monitor.enabled {
            refresh()
        }
    }

    @objc func refresh() {
        let available = SpeechModel.available
        if available != models { models = available }
        let installed = available.filter(\.installed)
        if installed != installedModels { installedModels = installed }
        let model = SpeechModel.selected(from: available)
        var next = SetupStatus(
            microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
            accessibility: AXIsProcessTrusted(),
            inputMonitoring: CGPreflightListenEventAccess(),
            modelInstalled: installed.contains(model), model: model,
            shortcutEnabled: binding != nil && !editingShortcut
        )
        if next.microphone && !status.microphone { refreshMicrophones() }
        // Menu-started takes also need Escape and Return without a bound shortcut.
        let controls = next.accessibility && next.canRecord && !editingShortcut
        if dictation.session.phase == .idle || editingShortcut || !(next.accessibility || next.inputMonitoring) {
            monitor.setEnabled(controls || next.shouldTryShortcut, filtering: controls)
        }
        next.shortcutActive = monitor.enabled
        next.controlsActive = next.shortcutActive && monitor.filtering
        dictation.automaticInsertion = next.accessibility
            && (UserDefaults.standard.object(forKey: "automaticInsertion") as? Bool ?? true)
        if next.modelInstalled && (!status.modelInstalled || status.model != model) {
            warm(model)
        }
        if next != status { status = next }
    }
}
