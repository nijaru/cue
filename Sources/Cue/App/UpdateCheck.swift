import Foundation
import Observation

@MainActor @Observable
final class Updates {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private(set) var result: UpdateCheck?
    private(set) var failed = false
    private(set) var checking = false
    @ObservationIgnored private var schedule: Task<Void, Never>?
    var automatic = UserDefaults.standard.bool(forKey: "automaticUpdateChecks") {
        didSet {
            UserDefaults.standard.set(automatic, forKey: "automaticUpdateChecks")
            reschedule()
        }
    }

    init() { reschedule() }

    private func reschedule() {
        schedule?.cancel()
        guard automatic, version != nil else { return }
        schedule = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                await self?.check()
                try? await Task.sleep(for: .seconds(86_400))
            }
        }
    }

    func check() async {
        guard !checking, let version else { return }
        checking = true
        failed = false
        defer { checking = false }
        do { result = try await UpdateCheck.latest(installed: version) }
        catch {
            guard !Task.isCancelled else { return }
            result = nil
            failed = true
        }
    }
}

/// A user-initiated availability check only. Never run an installer or a shell command.
enum UpdateCheck: Equatable {
    case current, unpublished, available(String)

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let assets: [Asset]
    }

    static func latest(installed: String) async throws -> Self {
        let url = URL(string: "https://api.github.com/repos/nijaru/cue/releases/latest")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 12))
        return try result(installed: installed, status: (response as? HTTPURLResponse)?.statusCode, data: data)
    }

    static func result(installed: String, status: Int?, data: Data) throws -> Self {
        if status == 404 { return .unpublished }
        guard status == 200 else { throw URLError(.badServerResponse) }
        let release = try JSONDecoder().decode(Release.self, from: data)
        func components(_ version: String) throws -> [Int] {
            let numbers = version.split(separator: ".").compactMap { Int($0) }
            guard numbers.count == 3, numbers.allSatisfy({ $0 >= 0 }),
                  numbers.map(String.init).joined(separator: ".") == version else {
                throw URLError(.cannotParseResponse)
            }
            return numbers
        }
        guard release.tag_name.hasPrefix("v") else { throw URLError(.cannotParseResponse) }
        let version = String(release.tag_name.dropFirst())
        guard try components(installed).lexicographicallyPrecedes(components(version)) else { return .current }
        guard release.assets.contains(where: { $0.name == "Cue-\(version)-macos-arm64.zip" }) else {
            throw URLError(.resourceUnavailable)
        }
        return .available(version)
    }
}
