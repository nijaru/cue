import Combine
import Sparkle

enum CheckSchedule: String, CaseIterable {
    case manual = "Manually"
    case hourly = "Hourly"
    case daily = "Daily"
    case weekly = "Weekly"

    var interval: TimeInterval? {
        switch self {
        case .manual: nil
        case .hourly: 3600
        case .daily: 86400
        case .weekly: 604800
        }
    }

    init(automatic: Bool, interval: TimeInterval) {
        self = automatic ? Self.allCases.first { $0.interval == interval } ?? .daily : .manual
    }
}

/// Only distribution bundles carry a feed. A local build must never replace itself.
@MainActor
final class Updates: NSObject, ObservableObject, SPUUpdaterDelegate, @MainActor SPUStandardUserDriverDelegate {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    @Published private(set) var canCheck = false
    @Published private(set) var schedule = CheckSchedule.manual
    @Published private(set) var availableVersion: String?
    @Published private(set) var lastCheck: Date?
    @Published private(set) var install = false
    private var controller: SPUStandardUpdaterController?
    private weak var dictation: LiveDictation?
    private var pending: (() -> Void)?
    var enabled: Bool { controller != nil }

    func start(dictation: LiveDictation) {
        self.dictation = dictation
        guard !enabled, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        controller.startUpdater()
        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .combineLatest(updater.publisher(for: \.updateCheckInterval))
            .map { CheckSchedule(automatic: $0, interval: $1) }
            .assign(to: &$schedule)
        updater.publisher(for: \.lastUpdateCheckDate).assign(to: &$lastCheck)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$install)
    }

    func check() { controller?.checkForUpdates(nil) }
    func setSchedule(_ value: CheckSchedule) {
        guard let updater = controller?.updater else { return }
        if let interval = value.interval { updater.updateCheckInterval = interval }
        updater.automaticallyChecksForUpdates = value != .manual
    }

    // Sparkle keeps the scheduled update ready until the user opens it from Cue.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                             andInImmediateFocus immediateFocus: Bool) -> Bool {
        // With no menu bar icon there is nowhere to put a quiet reminder.
        update.isCriticalUpdate || UserDefaults.standard.string(forKey: "placement") == Placement.dock.rawValue
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                  state: SPUUserUpdateState) {
        availableVersion = update.displayVersionString
    }

    func standardUserDriverWillFinishUpdateSession() {
        availableVersion = nil
    }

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
