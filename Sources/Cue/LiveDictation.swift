import CueCore
import Foundation

@MainActor
@Observable
final class LiveDictation {
    let session = DictationSession()
    private(set) var last: String?
    private(set) var message: String?
    private(set) var ready = false
    @ObservationIgnored private(set) var work: Task<Void, Never>?
    @ObservationIgnored private var take: Recording?
    private let record: @Sendable (Recording) async throws -> [Float]
    private let recognize: @Sendable ([Float]) async throws -> String

    init(record: @escaping @Sendable (Recording) async throws -> [Float] = { try await Microphone().record($0) },
         recognize: @escaping @Sendable ([Float]) async throws -> String = { try await Transcription.transcribe(samples: $0) }) {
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
                self?.ready = true
            }
            self.take = take
            work = Task { await run(take, id: id) }
        case .processing:
            // A quick release must not open a microphone after the gesture ends.
            guard ready else {
                send(.cancel)
                message = CaptureError.noSamples.localizedDescription
                return
            }
            take?.stop()
            take = nil
            ready = false
        }
    }

    private func discard() {
        work?.cancel()
        work = nil
        take?.stop()
        take = nil
        ready = false
    }

    private func run(_ take: Recording, id: UUID) async {
        do {
            try Task.checkCancellation()
            let samples = try await record(take)
            try Task.checkCancellation()
            guard session.phase == .processing(id) else { throw CaptureError.interrupted }
            let text = try await recognize(samples).trimmingCharacters(in: .whitespacesAndNewlines)
            session.finish(id) {
                if text.isEmpty { message = "No speech detected." } else { last = text }
                work = nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            send(.cancel)
            message = error.localizedDescription
        }
    }
}
