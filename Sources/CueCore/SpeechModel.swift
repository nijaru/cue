import Foundation

/// Every recognizer is one GGUF file. Catalog entries pin a download; imports
/// use the hash of Cue's private copy and never need the original again.
public struct SpeechModel: Hashable, Sendable {
    public let rawValue: String
    public let name: String
    public let role: String
    let filename: String
    let downloadBytes: Int
    let sha256: String
    let download: URL?

    @TaskLocal static var root = URL.applicationSupportDirectory.appending(path: "Cue/Models", directoryHint: .isDirectory)
    private static var preference: URL { root.appending(path: "selected") }
    public static var available: [Self] { catalog + imports }
    public static var selected: Self { selected(from: nil) }

    package static func selected(from models: [Self]?) -> Self {
        let id = try? String(contentsOf: preference, encoding: .utf8)
        if let model = catalog.first(where: { $0.rawValue == id }) { return model }
        let candidates = models ?? available
        return candidates.first { $0.rawValue == id } ?? candidates.first(where: \.installed) ?? .nano
    }

    public var imported: Bool { download == nil }
    var url: URL { Self.root.appending(path: rawValue).appending(path: filename) }
    public var stored: Bool { FileManager.default.fileExists(atPath: url.path) }
    public var installed: Bool { asset.installed }
    public var size: String { Self.formatBytes(downloadBytes) }

    static func formatBytes(_ bytes: Int) -> String {
        if bytes >= 1_000_000_000 {
            return String(format: "%.1f GB", Double(bytes) / 1_000_000_000)
        }
        return "\(max(1, (bytes + 500_000) / 1_000_000)) MB"
    }

    var asset: ModelAsset { ModelAsset(url: url, bytes: downloadBytes, sha256: sha256) }

    public func select() async throws {
        guard installed else { throw CueError.missingModel }
        try await RecognizerPool.shared.withRecognizer(self) { _ in
            try Task.checkCancellation()
            try rawValue.write(to: Self.preference, atomically: true, encoding: .utf8)
        }
    }

    public func remove() async throws {
        try await RecognizerPool.shared.modifyLibrary(changing: url) {
            let fm = FileManager.default
            let selected = Self.selected == self
            guard stored else { throw CueError.missingModel }
            try fm.removeItem(at: url)
            let folder = url.deletingLastPathComponent()
            if try fm.contentsOfDirectory(atPath: folder.path).isEmpty { try fm.removeItem(at: folder) }
            if selected, fm.fileExists(atPath: Self.preference.path) { try fm.removeItem(at: Self.preference) }
        }
    }

    public func install(progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        guard let download else { throw CueError.unsupportedModel }
        try await asset.install(from: download, progress: progress) { temp in
            try await RecognizerPool.shared.modifyLibrary(changing: url) { try asset.publish(temp) }
        }
    }
}
