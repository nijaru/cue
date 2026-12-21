import Foundation

typealias Recognizer = @Sendable ([Float], String?) async throws -> String

/// One resident recognizer per process. Keep inference and model changes exclusive
/// even across awaits: Core ML loading and prediction can outlive cancellation.
actor RecognizerPool {
    static let shared = RecognizerPool { model in
        guard model.installed else { throw CueError.missingModel }
        for file in model.files {
            try Task.checkCancellation()
            try file.verify(model.directory.appending(path: file.path))
        }
        if model == .full { return try CohereFull.load(from: model.directory) }
        if model == .nano { return try await Nano.load(from: model.directory) }
        if model == .ultra { return try await Ultra.load(from: model.directory) }
        return try await LocalModel.load(from: model.directory)
    }

    private let idle: Duration
    private let load: @Sendable (SpeechModel) async throws -> Recognizer
    private var resident: (model: SpeechModel, directory: URL, recognize: Recognizer)?
    private var busy = false
    private var stopping = false
    private var shutdownWaiters: [CheckedContinuation<Void, Never>] = []
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    private var expiry: Task<Void, Never>?
    private var releaseWhenIdle = false

    init(idle: Duration = .seconds(900), load: @escaping @Sendable (SpeechModel) async throws -> Recognizer) {
        self.idle = idle
        self.load = load
    }

    func withRecognizer<T: Sendable>(_ model: SpeechModel,
                                     perform: @Sendable (Recognizer) async throws -> T) async throws -> T {
        try await acquire()
        defer { finish() }
        try Task.checkCancellation()
        let directory = model.directory
        if let resident, resident.model == model, resident.directory == directory {
            return try await perform(resident.recognize)
        }
        resident = nil
        let recognize = try await load(model)
        try Task.checkCancellation()
        resident = (model, directory, recognize)
        return try await perform(recognize)
    }

    // Do not load a candidate alongside a resident model or delete files during inference.
    func modifyLibrary<T: Sendable>(_ action: @Sendable () async throws -> T) async throws -> T {
        try await acquire()
        defer { finish() }
        try Task.checkCancellation()
        resident = nil
        return try await action()
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        guard !stopping else { throw CancellationError() }
        if busy {
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { waiters.append((id, $0)) }
            } onCancel: {
                Task { await self.cancelWaiter(id) }
            }
        }
        busy = true
        expiry?.cancel()
    }

    // Metal must release its session before ggml's process-exit destructors run.
    func shutdown() async {
        stopping = true
        for waiter in waiters { waiter.continuation.resume(throwing: CancellationError()) }
        waiters.removeAll()
        if busy {
            await withCheckedContinuation { shutdownWaiters.append($0) }
        } else {
            release()
        }
    }

    func release() {
        if busy { releaseWhenIdle = true; return }
        expiry?.cancel()
        expiry = nil
        resident = nil
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func finish() {
        if !waiters.isEmpty {
            waiters.removeFirst().continuation.resume()
            return
        }
        busy = false
        if stopping {
            release()
            for waiter in shutdownWaiters { waiter.resume() }
            shutdownWaiters.removeAll()
        } else if releaseWhenIdle {
            releaseWhenIdle = false
            release()
        } else if resident != nil {
            expiry = Task {
                try? await Task.sleep(for: idle)
                if !Task.isCancelled { release() }
            }
        }
    }
}
