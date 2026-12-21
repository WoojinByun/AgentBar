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

/// What the popover and menu bar show about a new version.
enum UpdateAvailability: Equatable, Sendable {
    /// Nothing known. The footer offers a plain "Check for Updates".
    case none
    /// A scheduled check found a newer version that Sparkle did not show right away.
    case available(version: String?)
    /// The update is downloaded and staged; Sparkle installs it when the app quits.
    /// A menu bar app rarely quits, so the footer offers to install and relaunch now.
    case readyToInstall(version: String?)

    var isPending: Bool { self != .none }

    /// Footer button title for this state.
    var footerButtonTitle: String {
        switch self {
        case .none:
            return "Check for Updates"
        case .available(let version):
            if let version, !version.isEmpty { return "Update to \(version)" }
            return "Update Available"
        case .readyToInstall:
            return "Install & Relaunch"
        }
    }

    /// SF Symbol shown before the footer button title.
    var footerButtonSymbolName: String {
        switch self {
        case .none:
            return "arrow.triangle.2.circlepath"
        case .available, .readyToInstall:
            return "arrow.down.circle.fill"
        }
    }

    /// Footer button tooltip for this state.
    var footerButtonHelp: String {
        switch self {
        case .none:
            return "Check for a new version of AgentBar now"
        case .available(let version):
            return "\(Self.productName(version)) is available. Show the update"
        case .readyToInstall(let version):
            return "\(Self.productName(version)) is downloaded. Install it and relaunch now"
        }
    }

    private static func productName(_ version: String?) -> String {
        guard let version, !version.isEmpty else { return "A new version of AgentBar" }
        return "AgentBar \(version)"
    }
}

/// Sparkle auto-update (mirrors Paster's `UpdaterService`).
///
/// - Scheduled checks run in the background; when an update is found Sparkle shows its standard
///   prompt (Install / Remind Me Later / Skip This Version) if the app is in focus, otherwise the
///   menu bar shows a dot and the popover shows an "Update Available" button (gentle reminders).
/// - "Check for Updates…" is always available in Settings, even after "Skip This Version".
/// - With "Automatically download and install updates" on, Sparkle downloads and stages the update
///   silently and installs it only when the app quits. A menu bar app almost never quits, so the
///   staged update is surfaced too (dot + "Install & Relaunch"), and `SUScheduledImpatientCheckInterval`
///   (1 day, Info.plist) keeps the scheduler re-surfacing it daily instead of weekly.
/// - Builds without `SUFeedURL` (Debug builds) never start Sparkle.
@MainActor
final class UpdaterService: NSObject, ObservableObject {
    static let feedURLKey = "SUFeedURL"
    /// Sparkle's own user defaults key for the automatic check setting.
    static let automaticChecksDefaultsKey = "SUEnableAutomaticChecks"

    static let shared: UpdaterService = {
        let service = UpdaterService(hasFeed: hasFeed(in: Bundle.main.infoDictionary))
        if service.hasFeed {
            service.attach(SparkleUpdaterDriver(delegate: service))
        }
        return service
    }()

    /// Whether this build has an update feed. Debug builds do not, so they never update themselves.
    let hasFeed: Bool
    @Published private(set) var canCheckForUpdates = false
    /// What is known about a newer version. Drives the footer button and header button.
    @Published private(set) var availability: UpdateAvailability = .none {
        didSet { isUpdatePending = availability.isPending }
    }
    /// A newer version is available or staged and the user has not attended to it yet (menu bar dot).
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

    /// A scheduled check found an update and Sparkle left showing it to us (gentle reminder).
    /// `readyToInstall` is true when Sparkle resumed an update that is already staged for installation.
    func handleScheduledUpdateNotShown(version: String? = nil, readyToInstall: Bool = false) {
        if readyToInstall {
            availability = .readyToInstall(version: version)
        } else if case .readyToInstall = availability {
            // Keep the stronger state: the staged update is still waiting.
        } else {
            availability = .available(version: version)
        }
    }

    /// Sparkle downloaded and staged an update silently (automatic install) and will install it on quit.
    func handleUpdateStagedForInstallOnQuit(version: String?) {
        availability = .readyToInstall(version: version)
    }

    func handleUpdateAttended() {
        availability = .none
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
        let version = update.displayVersionString
        let readyToInstall = state.stage == .installing
        MainActor.assumeIsolated {
            handleScheduledUpdateNotShown(version: version, readyToInstall: readyToInstall)
        }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { handleUpdateAttended() }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { handleUpdateAttended() }
    }
}

// MARK: - Silent automatic updates

extension UpdaterService: SPUUpdaterDelegate {
    /// Called after Sparkle silently downloaded and staged an update (`SUAutomaticallyUpdate`).
    /// Without this the update waits invisibly for the app to quit, which a menu bar app rarely does.
    /// Returning `false` keeps Sparkle's scheduler running; the footer's "Install & Relaunch" runs a
    /// user-initiated check, which resumes the staged installation and offers "Install and Relaunch".
    nonisolated func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        let version = item.displayVersionString
        MainActor.assumeIsolated { handleUpdateStagedForInstallOnQuit(version: version) }
        return false
    }
}

// MARK: - Sparkle driver

@MainActor
private final class SparkleUpdaterDriver: UpdaterDriving {
    private let controller: SPUStandardUpdaterController
    private var canCheckObservation: NSKeyValueObservation?
    var onCanCheckForUpdatesChange: ((Bool) -> Void)?

    init(delegate: SPUUpdaterDelegate & SPUStandardUserDriverDelegate) {
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: delegate,
            userDriverDelegate: delegate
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
