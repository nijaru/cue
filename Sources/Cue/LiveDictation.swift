import CueCore
import Foundation

@MainActor
@Observable
final class LiveDictation {
    let session = DictationSession()
    var automaticInsertion = true
    private(set) var last: String?
    private(set) var message: String?
    private(set) var startedAt: Date?
    var ready: Bool { startedAt != nil }
    var waveform: [Double] { take?.waveform ?? [] }
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    // Keep the teardown barrier even when discard detaches the UI from a take.
    @ObservationIgnored private var capturing: Task<Void, Never>?
    @ObservationIgnored private var take: Recording?
    private let insertion: TextInsertion
    private let record: @Sendable (Recording) async throws -> [Float]
    private let recognize: @Sendable ([Float]) async throws -> String

    init(insertion: TextInsertion,
         record: @escaping @Sendable (Recording) async throws -> [Float] = { try await Microphone().record($0) },
         recognize: @escaping @Sendable ([Float]) async throws -> String = { try await Transcription.transcribe(samples: $0) }) {
        self.insertion = insertion
        self.record = record
        self.recognize = recognize
    }

    var symbol: String {
        switch session.phase {
        case .recording: ready ? "stop.circle.fill" : "mic.badge.plus"
        case .processing: "ellipsis.circle"
        case .idle: message == nil ? "waveform" : "exclamationmark.triangle"
        }
    }

    func stop(_ id: UUID) {
        guard session.phase == .recording(id) else { return }
        send(.toggle)
    }

    func clearMessage() { message = nil }

    func pasteLast() {
        guard session.phase == .idle, let last else { return }
        message = insertion.insert(last, into: insertion.focused())
    }

    func reset(shortcut: Shortcut) {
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
            message = nil
            let take = Recording { [weak self] in
                guard self?.session.phase == .recording(id) else { return }
                self?.startedAt = Date()
            }
            self.take = take
            let target = automaticInsertion ? insertion.focused() : nil
            work = Task { [capturing] in
                await capturing?.value
                await run(take, id: id, target: target)
            }
            capturing = work
        case .processing:
            // A quick release must not open a microphone after the gesture ends.
            // The audio queue can beat the main-actor readiness notification.
            guard ready || take?.samples.withLock({ !$0.isEmpty }) == true else {
                send(.cancel)
                message = CaptureError.noSamples.localizedDescription
                return
            }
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

    private func run(_ take: Recording, id: UUID, target: TextInsertion.Editor?) async {
        do {
            try Task.checkCancellation()
            let samples = try await record(take)
            try Task.checkCancellation()
            capturing = nil // A new capture needn't wait for inference.
            guard session.phase == .processing(id) else { throw CaptureError.interrupted }
            let text = try await recognize(samples).trimmingCharacters(in: .whitespacesAndNewlines)
            session.finish(id) {
                if text.isEmpty {
                    message = "No speech detected."
                } else {
                    last = text
                    if automaticInsertion { message = insertion.insert(text, into: target) }
                }
                work = nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            capturing = nil
            send(.cancel)
            message = error.localizedDescription
        }
    }
}
