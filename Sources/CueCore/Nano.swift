import CryptoKit
import Foundation

public enum Nano {
    struct File {
        let path: String
        let bytes: Int
        let sha256: String

        init(_ path: String, _ bytes: Int, _ sha256: String) {
            self.path = path
            self.bytes = bytes
            self.sha256 = sha256
        }

        func matchesSize(_ url: URL) -> Bool {
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) == bytes
        }

        func verify(_ url: URL) throws {
            guard matchesSize(url) else { throw CueError.invalidDownload(path) }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == sha256 else { throw CueError.invalidDownload(path) }
        }
    }

    static let directory = URL.applicationSupportDirectory
        .appending(path: "Cue/Models/nano-q8/\(revision)", directoryHint: .isDirectory)
    public static let downloadBytes = files.reduce(0) { $0 + $1.bytes }

    static func installed(at directory: URL) -> Bool {
        files.allSatisfy { $0.matchesSize(directory.appending(path: $0.path)) }
    }

    public static func install() async throws {
        if files.allSatisfy({ (try? $0.verify(directory.appending(path: $0.path))) != nil }) {
            return
        }
        let fm = FileManager.default
        let parent = directory.deletingLastPathComponent()
        let stage = parent.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: stage) }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let base = URL(string: "https://huggingface.co/FluidInference/cohere-transcribe-2.0-nano-coreml/resolve/\(revision)/q8/")!
        for file in files {
            try Task.checkCancellation()
            let destination = stage.appending(path: file.path)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let (temp, response) = try await session.download(from: base.appending(path: file.path))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CueError.invalidDownload(file.path)
            }
            try file.verify(temp)
            try fm.moveItem(at: temp, to: destination)
        }
        try Task.checkCancellation()
        if fm.fileExists(atPath: directory.path) {
            _ = try fm.replaceItemAt(directory, withItemAt: stage)
        } else {
            try fm.moveItem(at: stage, to: directory)
        }
    }
}
