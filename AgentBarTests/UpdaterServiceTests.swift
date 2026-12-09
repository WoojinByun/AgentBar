import XCTest
@testable import AgentBar

@MainActor
private final class FakeUpdaterDriver: UpdaterDriving {
    var automaticallyChecksForUpdates = false
    var canCheckForUpdates = true
    var onCanCheckForUpdatesChange: ((Bool) -> Void)?
    private(set) var checkCount = 0

    func checkForUpdates() {
        checkCount += 1
    }

    func setAutomatic(_ value: Bool) {
        automaticallyChecksForUpdates = value
    }
}

@MainActor
final class UpdaterServiceTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "UpdaterServiceTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    // MARK: Feed gating

    func testHasFeedRequiresNonEmptyHTTPSURL() {
        XCTAssertFalse(UpdaterService.hasFeed(in: nil))
        XCTAssertFalse(UpdaterService.hasFeed(in: [:]))
        XCTAssertFalse(UpdaterService.hasFeed(in: ["SUFeedURL": ""]))
        XCTAssertFalse(UpdaterService.hasFeed(in: ["SUFeedURL": "   "]))
        XCTAssertFalse(UpdaterService.hasFeed(in: ["SUFeedURL": "$(AGENTBAR_UPDATE_FEED_URL)"]))
        XCTAssertFalse(UpdaterService.hasFeed(in: ["SUFeedURL": "http://example.com/appcast.xml"]))
        XCTAssertTrue(UpdaterService.hasFeed(in: [
            "SUFeedURL": "https://github.com/WoojinByun/AgentBar/releases/latest/download/appcast.xml",
        ]))
    }

    /// Debug builds (the test host) have an empty SUFeedURL, so the shared updater never starts Sparkle.
    func testDebugBuildHasNoFeedAndCannotCheck() {
        XCTAssertFalse(UpdaterService.hasFeed(in: Bundle.main.infoDictionary))
        XCTAssertFalse(UpdaterService.shared.hasFeed)
        XCTAssertFalse(UpdaterService.shared.canCheckForUpdates)
    }

    func testInfoPlistCarriesPublicEdKey() {
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        XCTAssertEqual(key?.count, 44)
        XCTAssertEqual(key?.hasSuffix("="), true)
    }

    func testServiceWithoutFeedIgnoresDriver() {
        let service = UpdaterService(hasFeed: false, defaults: defaults)
        let driver = FakeUpdaterDriver()
        service.attach(driver)

        service.setAutomaticallyChecksForUpdates(true)
        service.checkForUpdates()

        XCTAssertFalse(driver.automaticallyChecksForUpdates)
        XCTAssertEqual(driver.checkCount, 0)
        XCTAssertFalse(service.canCheckForUpdates)
        XCTAssertFalse(service.automaticallyChecksForUpdates)
    }

    // MARK: Automatic check setting

    func testAttachTurnsAutomaticChecksOnWhenUserNeverChose() {
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        let driver = FakeUpdaterDriver()
        service.attach(driver)

        XCTAssertTrue(driver.automaticallyChecksForUpdates)
        XCTAssertTrue(service.automaticallyChecksForUpdates)
    }

    func testAttachKeepsUserChoiceToDisableAutomaticChecks() {
        defaults.set(false, forKey: UpdaterService.automaticChecksDefaultsKey)
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        let driver = FakeUpdaterDriver()
        service.attach(driver)

        XCTAssertFalse(driver.automaticallyChecksForUpdates)
        XCTAssertFalse(service.automaticallyChecksForUpdates)
    }

    func testToggleWritesThroughToSparkle() {
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        let driver = FakeUpdaterDriver()
        service.attach(driver)

        service.setAutomaticallyChecksForUpdates(false)
        XCTAssertFalse(driver.automaticallyChecksForUpdates)
        XCTAssertFalse(service.automaticallyChecksForUpdates)

        service.setAutomaticallyChecksForUpdates(true)
        XCTAssertTrue(driver.automaticallyChecksForUpdates)
        XCTAssertTrue(service.automaticallyChecksForUpdates)
    }

    func testRefreshPicksUpChangeMadeInSparklePrompt() {
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        let driver = FakeUpdaterDriver()
        service.attach(driver)

        driver.setAutomatic(false)
        service.refresh()

        XCTAssertFalse(service.automaticallyChecksForUpdates)
    }

    // MARK: Manual check ("later" path)

    func testManualCheckForwardsToSparkleOnlyWhenAllowed() {
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        let driver = FakeUpdaterDriver()
        service.attach(driver)

        service.checkForUpdates()
        XCTAssertEqual(driver.checkCount, 1)

        driver.canCheckForUpdates = false
        service.checkForUpdates()
        XCTAssertEqual(driver.checkCount, 1, "No second session while Sparkle is busy")
    }

    func testCanCheckForUpdatesFollowsSparkle() {
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        let driver = FakeUpdaterDriver()
        driver.canCheckForUpdates = false
        service.attach(driver)
        XCTAssertFalse(service.canCheckForUpdates)

        driver.onCanCheckForUpdatesChange?(true)
        XCTAssertTrue(service.canCheckForUpdates)
    }

    // MARK: Gentle reminder indicator

    func testPendingIndicatorSetByUnshownScheduledUpdateAndClearedWhenAttended() {
        let service = UpdaterService(hasFeed: true, defaults: defaults)
        XCTAssertFalse(service.isUpdatePending)

        service.handleScheduledUpdateNotShown()
        XCTAssertTrue(service.isUpdatePending)

        service.handleUpdateAttended()
        XCTAssertFalse(service.isUpdatePending)
    }
}
