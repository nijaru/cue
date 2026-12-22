import Accelerate
import AVFoundation
import CoreAudio
import CueCore
import Synchronization

/// One stop signal per take. Ending the stream wakes the recorder on stop,
/// interruption or task cancellation, even if the device emits no more buffers.
final class Recording: Sendable {
    let samples = Mutex<[Float]>([])

    init(ready: @escaping @MainActor @Sendable () -> Void) { self.ready = ready }

    @MainActor private var meterStart = 0

    /// Ignore the cue and a short output latency allowance in the meter only.
    /// Speech can overlap the cue, so keep every sample for recognition.
    @MainActor func markStartSound() {
        meterStart = samples.withLock { $0.count } + (ReadySound.durationMilliseconds + 40) * 16
    }

    /// Twenty 40 ms peaks, aligned to the audio clock rather than UI redraws.
    @MainActor var waveform: [Double] {
        let width = 640
        return samples.withLock { audio in
            (0..<20).map { index in
                let end = audio.count - (19 - index) * width
                guard end > meterStart else { return 0 }
                let peak = vDSP.maximumMagnitude(audio[max(meterStart, end - width)..<end])
                return min(1, sqrt(Double(peak)))
            }
        }
    }
    let end = AsyncThrowingStream<Void, Error>.makeStream()
    let ready: @MainActor @Sendable () -> Void

    // A device can stop delivering buffers without disconnecting. Silent audio
    // still advances the sample count; never time out a pause in speech.
    func watchProgress(wait: @Sendable () async throws -> Void = {
        try await Task.sleep(for: .seconds(3))
    }) async throws {
        var previous = 0
        while true {
            try await wait()
            try Task.checkCancellation()
            let count = samples.withLock { $0.count }
            guard count > previous else { interrupt(); return }
            previous = count
        }
    }

    func stop() { end.continuation.finish() }
    func interrupt() { end.continuation.finish(throwing: CaptureError.interrupted) }
}

enum CaptureError: LocalizedError {
    case permission, noDevice, disconnected, interrupted, noSamples, limit

    var errorDescription: String? {
        switch self {
        case .permission: "Allow microphone access in System Settings → Privacy & Security."
        case .disconnected: "Selected microphone unavailable. Choose another in Settings."
        case .noDevice: "No non-Bluetooth microphone available."
        case .interrupted: "Microphone capture interrupted."
        case .noSamples: "Wait for the meter before speaking."
        case .limit: "Recording reached the one-hour limit."
        }
    }
}

/// Input-only AVFoundation capture. Never change the system default device.
actor Microphone {
    static func automaticInput(_ transports: [Int32], preferred: Int?) -> Int? {
        let available = transports.indices.filter { index in
            let transport = UInt32(bitPattern: transports[index])
            return transport != kAudioDeviceTransportTypeBluetooth
                && transport != kAudioDeviceTransportTypeBluetoothLE
        }
        if let preferred, available.contains(preferred) { return preferred }
        return available.first { UInt32(bitPattern: transports[$0]) == kAudioDeviceTransportTypeBuiltIn }
            ?? available.first
    }

    static var audioSettings: [String: Any] { Transcription.pcmSettings }

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices.filter { $0.isConnected && !$0.isSuspended }
    }

    static func selectedIndex(in devices: [AVCaptureDevice], uid: String) throws -> Int {
        if !uid.isEmpty {
            guard let index = devices.firstIndex(where: { $0.uniqueID == uid }) else {
                throw CaptureError.disconnected
            }
            return index
        }
        let preferred = AVCaptureDevice.default(for: .audio)?.uniqueID
        guard let index = automaticInput(devices.map(\.transportType),
            preferred: devices.firstIndex { $0.uniqueID == preferred }) else { throw CaptureError.noDevice }
        return index
    }

    func record(_ take: Recording) async throws -> [Float] {
        try Task.checkCancellation()
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw CaptureError.permission
        }
        let devices = Self.devices()
        let uid = UserDefaults.standard.string(forKey: "microphoneUID") ?? ""
        let device = devices[try Self.selectedIndex(in: devices, uid: uid)]
        let input = try AVCaptureDeviceInput(device: device)
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input) else { throw CaptureError.interrupted }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw CaptureError.interrupted }
        session.addOutput(output)
        output.audioSettings = Self.audioSettings
        let sink = SampleSink(take: take)
        let queue = DispatchQueue(label: "Cue.Microphone", qos: .userInitiated)
        output.setSampleBufferDelegate(sink, queue: queue)
        let center = NotificationCenter.default
        let observers = [
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { _ in take.interrupt() },
            center.addObserver(forName: AVCaptureSession.didStopRunningNotification, object: session, queue: nil) { _ in take.interrupt() },
            center.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: device, queue: nil) { _ in take.interrupt() },
        ]
        defer {
            observers.forEach(center.removeObserver)
            if session.isRunning { session.stopRunning() }
            output.setSampleBufferDelegate(nil, queue: nil)
            withExtendedLifetime(sink) {}
        }
        try Task.checkCancellation()
        session.startRunning()
        try Task.checkCancellation()
        guard session.isRunning else { throw CaptureError.interrupted }
        let watchdog = Task { try await take.watchProgress() }
        defer { watchdog.cancel() }
        for try await _ in take.end.stream {}
        try Task.checkCancellation()
        session.stopRunning()
        let samples = queue.sync { take.samples.withLock { $0 } }
        guard !samples.isEmpty else { throw CaptureError.noSamples }
        return samples
    }
}

final class SampleSink: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, Sendable {
    let take: Recording

    init(take: Recording) { self.take = take }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        append(buffer)
    }

    func append(_ buffer: CMSampleBuffer) {
        let count = buffer.numSamples
        take.samples.withLock { samples in
            guard samples.count + count <= 3600 * 16_000 else {
                take.end.continuation.finish(throwing: CaptureError.limit)
                return
            }
            let start = samples.count
            guard Transcription.append(buffer, to: &samples) else { take.interrupt(); return }
            if start == 0 { Task { @MainActor [take] in take.ready() } }
        }
    }
}
