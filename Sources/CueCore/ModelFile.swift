import CryptoKit
import Foundation

struct ModelFile: Codable, Hashable, Sendable {
    let path: String
    let bytes: Int
    let sha256: String

    init(_ path: String, _ bytes: Int, _ sha256: String) {
        self.path = path
        self.bytes = bytes
        self.sha256 = sha256
    }

    func matchesSize(_ url: URL) -> Bool {
        guard let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]) else { return false }
        return info.isRegularFile == true && info.fileSize == bytes
    }

    func verify(_ url: URL) throws {
        guard matchesSize(url) else { throw CueError.invalidDownload(path) }
        guard try Self.digest(url) == sha256 else { throw CueError.invalidDownload(path) }
    }

    static func digest(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
