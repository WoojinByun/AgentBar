import AppKit
import Combine
import Sparkle

/// The parts of Sparkle's updater that `UpdaterService` drives. A protocol so tests can substitute a fake.
@MainActor
protocol UpdaterDriving: AnyObject {
    var automaticallyChecksForUpdates: Bool { get set }
    var canCheckForUpdates: Bool { get }
    /// Called with the new value whenever `canCheckForUpdates` changes.
    var onCanCheckForUpdatesChange: ((Bool) -> Void)? { get set }
    /// User-initiated check. Sparkle ignores "Skip This Version" for these checks and
    /// brings an update that a scheduled check already found back into focus.
    func checkForUpdates()
}

/// Sparkle auto-update (mirrors Paster's `UpdaterService`).
///
/// - Scheduled checks run in the background; when an update is found Sparkle shows its standard
///   prompt (Install / Remind Me Later / Skip This Version) if the app is in focus, otherwise the
///   menu bar shows a dot and the popover shows an "Update Available" button (gentle reminders).
/// - "Check for Updates…" is always available in Settings, even after "Skip This Version".
/// - Builds without `SUFeedURL` (Debug builds) never start Sparkle.
@MainActor
final class UpdaterService: NSObject, ObservableObject {
    static let feedURLKey = "SUFeedURL"
    /// Sparkle's own user defaults key for the automatic check setting.
    static let automaticChecksDefaultsKey = "SUEnableAutomaticChecks"

    static let shared: UpdaterService = {
        let service = UpdaterService(hasFeed: hasFeed(in: Bundle.main.infoDictionary))
        if service.hasFeed {
            service.attach(SparkleUpdaterDriver(userDriverDelegate: service))
        }
        return service
    }()

    /// Whether this build has an update feed. Debug builds do not, so they never update themselves.
    let hasFeed: Bool
    @Published private(set) var canCheckForUpdates = false
    /// A scheduled check found an update that Sparkle did not show right away.
    @Published private(set) var isUpdatePending = false
    @Published private(set) var automaticallyChecksForUpdates = false

    private var driver: UpdaterDriving?
    private let defaults: UserDefaults

    init(hasFeed: Bool, defaults: UserDefaults = .standard) {
        self.hasFeed = hasFeed
        self.defaults = defaults
        super.init()
    }

    static func hasFeed(in info: [String: Any]?) -> Bool {
        guard let value = info?[feedURLKey] as? String else { return false }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme == "https" else { return false }
        return true
    }

    /// Connects the Sparkle driver. Ignored for builds without a feed.
    func attach(_ driver: UpdaterDriving) {
        guard hasFeed else { return }
        self.driver = driver
        // Default ON. If the user never chose, turn it on so Sparkle skips its permission prompt.
        if defaults.object(forKey: Self.automaticChecksDefaultsKey) == nil {
            driver.automaticallyChecksForUpdates = true
        }
        automaticallyChecksForUpdates = driver.automaticallyChecksForUpdates
        canCheckForUpdates = driver.canCheckForUpdates
        driver.onCanCheckForUpdatesChange = { [weak self] canCheck in
            self?.canCheckForUpdates = canCheck
        }
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        guard let driver else { return }
        driver.automaticallyChecksForUpdates = enabled
        automaticallyChecksForUpdates = driver.automaticallyChecksForUpdates
    }

    /// Re-reads the setting (it may have been changed from Sparkle's own prompt).
    func refresh() {
        guard let driver else { return }
        automaticallyChecksForUpdates = driver.automaticallyChecksForUpdates
        canCheckForUpdates = driver.canCheckForUpdates
    }

    func checkForUpdates() {
        guard let driver, driver.canCheckForUpdates else { return }
        // Accessory app: bring Sparkle's window to the front.
        NSApp.activate(ignoringOtherApps: true)
        driver.checkForUpdates()
    }

    func handleScheduledUpdateNotShown() {
        isUpdatePending = true
    }

    func handleUpdateAttended() {
        isUpdatePending = false
    }
}

// MARK: - Gentle scheduled update reminders

extension UpdaterService: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Let Sparkle show the prompt itself only when the app was just launched and is in focus.
    /// Otherwise the menu bar dot and popover button announce the update.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard !state.userInitiated, !handleShowingUpdate else { return }
        MainActor.assumeIsolated { handleScheduledUpdateNotShown() }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { handleUpdateAttended() }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { handleUpdateAttended() }
    }
}

// MARK: - Sparkle driver

@MainActor
private final class SparkleUpdaterDriver: UpdaterDriving {
    private let controller: SPUStandardUpdaterController
    private var canCheckObservation: NSKeyValueObservation?
    var onCanCheckForUpdatesChange: ((Bool) -> Void)?

    init(userDriverDelegate: SPUStandardUserDriverDelegate) {
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: userDriverDelegate
        )
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] _, change in
            let canCheck = change.newValue ?? false
            Task { @MainActor in
                self?.onCanCheckForUpdatesChange?(canCheck)
            }
        }
    }

    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
