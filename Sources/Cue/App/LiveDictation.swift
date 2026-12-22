import CueCore
import Foundation

@MainActor
@Observable
final class LiveDictation {
    let session = DictationSession()
    var automaticInsertion = true
    weak var cleanup: CleanupSettings?
    private(set) var last: String?
    enum Notice: Equatable {
        case noSpeech
        case message(String)
    }
    private(set) var notice: Notice?
    var message: String? {
        switch notice {
        case .noSpeech: "No speech"
        case .message(let text): text
        case nil: nil
        }
    }
    private(set) var startedAt: Date?
    var ready: Bool { startedAt != nil }
    var waveform: [Double] { take?.waveform ?? [] }
    private(set) var finalWaveform: [Double] = []
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    // Keep the teardown barrier even when discard detaches the UI from a take.
    @ObservationIgnored private var capturing: (id: UUID, task: Task<Void, Never>)?
    @ObservationIgnored private var take: Recording?
    private let insertion: TextInsertion
    private let record: @Sendable (Recording) async throws -> [Float]
    private let recognize: (@Sendable ([Float]) async throws -> String)?

    init(insertion: TextInsertion,
         record: @escaping @Sendable (Recording) async throws -> [Float] = { try await Microphone().record($0) },
         recognize: (@Sendable ([Float]) async throws -> String)? = nil) {
        self.insertion = insertion
        self.record = record
        self.recognize = recognize
    }

    var statusSymbol: String? {
        switch session.phase {
        case .recording: return ready ? "stop.circle.fill" : "mic.badge.plus"
        case .processing: return "ellipsis.circle"
        case .idle:
            if case .message = notice { return "exclamationmark.triangle" }
            return nil
        }
    }

    func stop(_ id: UUID) {
        guard session.phase == .recording(id) else { return }
        send(.toggle)
    }

    func markStartSound() { take?.markStartSound() }

    func clearMessage() { notice = nil }

    func interruptInsertion() { insertion.interrupt() }

    func finishPaste() { insertion.finish() }

    private func deliver(_ text: String, into target: TextInsertion.Target) {
        notice = insertion.insert(text, into: target) { [weak self] in
            guard let self, session.phase == .idle, last == text else { return }
            notice = .message("Paste not confirmed. Copied to clipboard.")
        }.map(Notice.message)
    }

    func pasteLast() {
        guard session.phase == .idle, let last else { return }
        insertion.interrupt()
        deliver(last, into: insertion.target())
        insertion.interrupt()
    }

    func reset(shortcut: Shortcut) {
        insertion.interrupt()
        session.reset(shortcut: shortcut)
        discard()
    }

    func send(_ input: Shortcut.Input, at time: Double = ProcessInfo.processInfo.systemUptime) {
        let previous = session.phase
        _ = session.receive(input, at: time)
        guard previous != session.phase else { return }
        switch session.phase {
        case .idle: discard()
        case .recording(let id):
            discard()
            notice = nil
            let take = Recording { [weak self] in
                guard self?.session.phase == .recording(id) else { return }
                self?.startedAt = Date()
            }
            self.take = take
            let target = insertion.target(automatic: automaticInsertion)
            let model = SpeechModel.selected
            let language = model.dictationLanguage
            let clean = cleanup.flatMap { settings in
                settings.enabled && (settings.selected.imported || language == nil || language == "en")
                    ? settings.selected : nil
            }
            if let clean { Task(priority: .utility) { try? await Cleanup.shared.prepare(clean) } }
            if recognize == nil {
                Task(priority: .utility) { try? await Transcription.prewarm(model) }
            }
            let task = Task { [previous = capturing?.task] in
                await previous?.value
                await run(take, id: id, target: target, model: model, language: language, clean: clean)
            }
            work = task
            capturing = (id, task)
        case .processing:
            // A quick release must not open a microphone after the gesture ends.
            // The audio queue can beat the main-actor readiness notification.
            guard ready || take?.samples.withLock({ !$0.isEmpty }) == true else {
                send(.cancel)
                notice = .message(CaptureError.noSamples.localizedDescription)
                return
            }
            finalWaveform = waveform
            take?.stop()
            take = nil
            startedAt = nil
        }
    }

    private func discard() {
        work?.cancel()
        work = nil
        take?.stop()
        take = nil
        startedAt = nil
    }

    private func run(_ take: Recording, id: UUID, target: TextInsertion.Target,
                     model: SpeechModel, language: String?, clean: CleanupModel?) async {
        do {
            try Task.checkCancellation()
            if recognize == nil && !model.installed { throw CueError.missingModel }
            let samples = try await record(take)
            try Task.checkCancellation()
            capturing = nil // A new capture needn't wait for inference.
            guard session.phase == .processing(id) else { throw CaptureError.interrupted }
            let raw: String
            if let recognize { raw = try await recognize(samples) }
            else { raw = try await Transcription.transcribe(samples: samples, model: model, language: language) }
            let transcript = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            var text = transcript
            if let clean { text = await Cleanup.shared.apply(transcript, language: language, model: clean) }
            try Task.checkCancellation()
            session.finish(id) {
                if text.isEmpty {
                    notice = .noSpeech
                } else {
                    last = text
                    deliver(text, into: target)
                }
                work = nil
            }
        } catch {
            if capturing?.id == id { capturing = nil }
            guard !Task.isCancelled else { return }
            send(.cancel)
            notice = .message(error.localizedDescription)
        }
    }
}
