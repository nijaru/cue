import Combine
import Sparkle

/// Only distribution bundles carry a feed. A local build must never replace itself.
@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    @Published private(set) var canCheck = false
    @Published private(set) var automatic = false
    @Published private(set) var install = false
    private var controller: SPUStandardUpdaterController?
    private weak var dictation: LiveDictation?
    private var pending: (() -> Void)?
    var enabled: Bool { controller != nil }

    func start(dictation: LiveDictation) {
        self.dictation = dictation
        guard !enabled, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        controller.startUpdater()
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automatic)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$install)
    }

    func check() { controller?.checkForUpdates(nil) }
    func setAutomatic(_ value: Bool) { controller?.updater.automaticallyChecksForUpdates = value }
    func setInstall(_ value: Bool) { controller?.updater.automaticallyDownloadsUpdates = value }

    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        postponeIfBusy(installHandler)
    }

    func postponeIfBusy(_ installHandler: @escaping () -> Void) -> Bool {
        guard let dictation, dictation.session.phase != .idle else { return false }
        pending = installHandler
        return true
    }

    func resumeIfIdle() {
        guard dictation?.session.phase == .idle else { return }
        let resume = pending
        pending = nil
        resume?()
    }
}
