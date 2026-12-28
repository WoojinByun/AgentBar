import XCTest
import AppKit
import SwiftUI
@testable import AgentBar

@MainActor
final class DetailPopoverViewTests: XCTestCase {

    func testDetailPopoverScrollsWhenUsageRowsOverflow() {
        let viewModel = UsageViewModel(providers: [])
        viewModel.usageData = makeUsageRows(count: 36)

        let rendered = renderPopover(viewModel: viewModel)
        let scrollView = waitForScrollViewLayout(in: rendered.hostingView)

        XCTAssertNotNil(scrollView, "Expected a scroll view when usage data is present.")
        guard let scrollView else { return }

        let viewportHeight = scrollView.contentView.bounds.height
        let documentHeight = scrollView.documentView?.bounds.height ?? 0
        let viewportWidth = scrollView.contentView.bounds.width
        let documentWidth = scrollView.documentView?.bounds.width ?? 0

        XCTAssertGreaterThan(
            documentHeight,
            viewportHeight,
            "Expected overflow rows to exceed the viewport so content is scrollable."
        )
        XCTAssertGreaterThan(viewportWidth, 0, "Expected a non-zero scroll viewport width.")
        XCTAssertEqual(
            documentWidth,
            viewportWidth,
            accuracy: 2.0,
            "Expected usage rows to expand to the full scroll viewport width."
        )

        withExtendedLifetime(rendered.window) {}
    }

    func testDetailPopoverReservesSpaceOutsideScrollRegionForFooter() {
        let viewModel = UsageViewModel(providers: [])
        viewModel.usageData = makeUsageRows(count: 36)

        let rendered = renderPopover(viewModel: viewModel)
        let scrollView = waitForScrollViewLayout(in: rendered.hostingView)

        XCTAssertNotNil(scrollView, "Expected a scroll view when usage data is present.")
        guard let scrollView else { return }

        let scrollFrame = scrollView.convert(scrollView.bounds, to: rendered.hostingView)
        XCTAssertGreaterThan(scrollFrame.height, 0, "Expected a non-zero scroll region height after layout.")
        let nonScrollHeight = rendered.hostingView.bounds.height - scrollFrame.height
        XCTAssertGreaterThan(
            nonScrollHeight,
            80,
            "Expected fixed header/footer chrome to remain visible outside the scroll region."
        )

        withExtendedLifetime(rendered.window) {}
    }

    func testDetailPopoverFitsHeightToFewUsageRows() {
        let viewModel = UsageViewModel(providers: [])
        viewModel.usageData = makeUsageRows(count: 2)

        let rendered = renderPopover(viewModel: viewModel)
        let scrollView = waitForScrollViewLayout(in: rendered.hostingView)
        let fittingSize = waitForFittingSize(of: rendered.hostingView)

        XCTAssertNotNil(scrollView, "Expected a scroll view when usage data is present.")
        guard let scrollView else { return }

        let viewportHeight = scrollView.contentView.bounds.height
        let documentHeight = scrollView.documentView?.bounds.height ?? 0
        XCTAssertEqual(
            viewportHeight,
            documentHeight,
            accuracy: 1.0,
            "Expected the scroll region to shrink to the rows instead of leaving blank space."
        )
        XCTAssertLessThan(
            fittingSize.height,
            DetailPopoverView.maxServiceListHeight,
            "Expected the popover to be shorter than the scroll cap when only two rows are shown."
        )
        XCTAssertEqual(fittingSize.width, DetailPopoverView.popoverWidth, accuracy: 0.5)

        withExtendedLifetime(rendered.window) {}
    }

    func testDetailPopoverCapsHeightWhenUsageRowsOverflow() {
        let viewModel = UsageViewModel(providers: [])
        viewModel.usageData = makeUsageRows(count: 36)

        let rendered = renderPopover(viewModel: viewModel)
        let scrollView = waitForScrollViewLayout(in: rendered.hostingView)
        let fittingSize = waitForFittingSize(of: rendered.hostingView)

        XCTAssertNotNil(scrollView, "Expected a scroll view when usage data is present.")
        guard let scrollView else { return }

        XCTAssertEqual(
            scrollView.contentView.bounds.height,
            DetailPopoverView.maxServiceListHeight,
            accuracy: 1.0,
            "Expected the scroll region to stop growing at the cap."
        )
        XCTAssertLessThanOrEqual(fittingSize.height, 480, "Expected the popover height to stay capped.")

        withExtendedLifetime(rendered.window) {}
    }

    /// The update button sits in the left footer column next to the version, so no update state
    /// (longest title: "Install & Relaunch") or long error text may widen or grow the footer.
    func testFooterUpdateButtonStaysInLeftColumnWithoutChangingPopoverSize() {
        let defaults = UserDefaults(suiteName: "DetailPopoverViewTests.\(UUID().uuidString)")!
        func fittingSize(error: String?, stage: (UpdaterService) -> Void) -> NSSize {
            let updater = UpdaterService(hasFeed: true, defaults: defaults)
            stage(updater)
            let viewModel = UsageViewModel(providers: [])
            viewModel.usageData = makeUsageRows(count: 2)
            viewModel.lastError = error
            let rendered = renderPopover(viewModel: viewModel, updater: updater)
            let size = waitForFittingSize(of: rendered.hostingView)
            withExtendedLifetime(rendered.window) {}
            return size
        }

        let idle = fittingSize(error: nil) { _ in }
        let available = fittingSize(error: nil) { $0.handleScheduledUpdateNotShown(version: "0.11", readyToInstall: false) }
        let staged = fittingSize(error: nil) { $0.handleUpdateStagedForInstallOnQuit(version: "0.11") }
        let withError = fittingSize(error: "Claude: The operation couldn't be completed. (NSURLErrorDomain error -1009.)") { _ in }

        for size in [idle, available, staged, withError] {
            XCTAssertEqual(size.width, DetailPopoverView.popoverWidth, accuracy: 0.5)
        }
        XCTAssertEqual(available.height, idle.height, accuracy: 0.5, "Update available must not grow the footer.")
        XCTAssertEqual(staged.height, idle.height, accuracy: 0.5, "Install & Relaunch must not grow the footer.")
        XCTAssertGreaterThan(withError.height, 0)
    }

    func testBuyMeACoffeeButtonIsNotShown() {
        let view = DetailPopoverView(viewModel: UsageViewModel(providers: []))

        XCTAssertFalse(view.isBMCButtonVisibleForTesting())
    }

    func testPopoverWidthAccommodatesResetTimestamps() {
        XCTAssertEqual(DetailPopoverView.popoverWidth, 350)
    }

    func testSortedForDisplayOrdersByHighestUsageDescending() {
        let input = [
            UsageData.mock(service: .claude, fiveHourPct: 0.20, weeklyPct: 0.40),
            UsageData.mock(service: .codex, fiveHourPct: 0.90, weeklyPct: 0.10),
            UsageData.mock(service: .gemini, fiveHourPct: 0.50, weeklyPct: 0.60)
        ]

        let sorted = DetailPopoverView.sortedForDisplay(input)

        XCTAssertEqual(sorted.map(\.service), [.codex, .gemini, .claude])
    }

    func testSortedForDisplayUsesServiceOrderAsTieBreaker() {
        let input = [
            UsageData.mock(service: .zai, fiveHourPct: 0.50, weeklyPct: 0.50),
            UsageData.mock(service: .codex, fiveHourPct: 0.50, weeklyPct: 0.50),
            UsageData.mock(service: .claude, fiveHourPct: 0.50, weeklyPct: 0.50)
        ]

        let sorted = DetailPopoverView.sortedForDisplay(input)

        XCTAssertEqual(sorted.map(\.service), [.claude, .codex, .zai])
    }

    func testSortedForDisplayOrdersAccountsByLabelRegardlessOfUsage() {
        let rows = [
            makeAccountUsage(label: "C2", index: 0, fiveHourPct: 0.71),
            makeAccountUsage(label: "C1", index: 1, fiveHourPct: 0.30)
        ]

        let sorted = DetailPopoverView.sortedForDisplay(rows)

        XCTAssertEqual(sorted.map(\.accountLabel), ["C1", "C2"])
    }

    func testSortedForDisplayComparesAccountLabelsNaturallyIgnoringCase() {
        let rows = [
            makeAccountUsage(label: "C10", index: 0, fiveHourPct: 0.90),
            makeAccountUsage(label: "c2", index: 1, fiveHourPct: 0.10),
            makeAccountUsage(label: "C1", index: 2, fiveHourPct: 0.20)
        ]

        let sorted = DetailPopoverView.sortedForDisplay(rows)

        XCTAssertEqual(sorted.map(\.accountLabel), ["C1", "c2", "C10"])
    }

    func testSortedForDisplayKeepsServiceGroupTogether() {
        let rows = [
            makeAccountUsage(label: "C1", index: 0, fiveHourPct: 0.30),
            UsageData.mock(service: .codex, fiveHourPct: 0.50, weeklyPct: 0),
            makeAccountUsage(label: "C2", index: 1, fiveHourPct: 0.71),
            UsageData.mock(service: .gemini, fiveHourPct: 0.90, weeklyPct: 0)
        ]

        let sorted = DetailPopoverView.sortedForDisplay(rows)

        XCTAssertEqual(sorted.map(\.service), [.gemini, .claude, .claude, .codex])
        XCTAssertEqual(sorted.compactMap(\.accountLabel), ["C1", "C2"])
    }

    func testSortedForDisplayKeepsUnlabelledAccountAtItsPosition() {
        let rows = [
            makeAccountUsage(label: "B", index: 0, fiveHourPct: 0.10),
            makeAccountUsage(label: nil, index: 1, fiveHourPct: 0.90),
            makeAccountUsage(label: "A", index: 2, fiveHourPct: 0.20)
        ]

        let sorted = DetailPopoverView.sortedForDisplay(rows)

        XCTAssertEqual(sorted.map(\.accountLabel), ["A", nil, "B"])
    }

    func testSortedForDisplayKeepsUnavailableRows() {
        let unavailable = UsageData(
            service: .claude,
            fiveHourUsage: UsageMetric(used: 1, total: 100, unit: .percent, resetTime: nil),
            weeklyUsage: nil,
            lastUpdated: Date(),
            isAvailable: false
        )
        let available = UsageData.mock(service: .codex, fiveHourPct: 0.30, weeklyPct: 0.30)

        let sorted = DetailPopoverView.sortedForDisplay([unavailable, available])

        XCTAssertEqual(sorted.count, 2)
        XCTAssertTrue(sorted.contains { $0.service == .claude && !$0.isAvailable })
    }

    func testResolvedVersionStringShowsBundleVersionNotCommitHash() {
        let version = DetailPopoverView.resolvedVersionString(from: [
            "GitVersionTag": "v9.9.9",
            "GitCommitHash": "abc1234",
            "CFBundleShortVersionString": "0.5",
            "CFBundleVersion": "1"
        ])

        XCTAssertEqual(version, "v0.5")
    }

    func testResolvedVersionStringAppendsMeaningfulBuildNumber() {
        XCTAssertEqual(
            DetailPopoverView.resolvedVersionString(from: ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "42"]),
            "v1.2.3 (42)"
        )
        XCTAssertEqual(
            DetailPopoverView.resolvedVersionString(from: ["CFBundleShortVersionString": "1.2.3", "CFBundleVersion": "1.2.3"]),
            "v1.2.3"
        )
        XCTAssertEqual(
            DetailPopoverView.resolvedVersionString(from: ["CFBundleShortVersionString": "v2.0"]),
            "v2.0"
        )
    }

    func testResolvedVersionStringReturnsUnknownWhenVersionMissing() {
        XCTAssertEqual(DetailPopoverView.resolvedVersionString(from: nil), "unknown")
        XCTAssertEqual(DetailPopoverView.resolvedVersionString(from: [:]), "unknown")
        XCTAssertEqual(DetailPopoverView.resolvedVersionString(from: ["GitCommitHash": "abc1234"]), "unknown")
    }

    func testResetTimestampTextShowsLocalDateTimeAndKoreanWeekday() {
        let resetTime = Date(timeIntervalSince1970: 1_788_873_180)

        let text = MetricRow.resetTimestampText(for: resetTime, timeZone: TimeZone(secondsFromGMT: 0)!)

        XCTAssertEqual(text, "09/08(화) 13:13")
    }

    func testMetricRowShowsExactResetTimeForFiveHourAndSevenDayWindows() {
        XCTAssertTrue(MetricRow.showsExactResetTime(for: "5h"))
        XCTAssertTrue(MetricRow.showsExactResetTime(for: "7d"))
        XCTAssertFalse(MetricRow.showsExactResetTime(for: "1d"))
    }

    // MARK: - Limit reset row

    private static let seoul = TimeZone(identifier: "Asia/Seoul")!

    func testLimitResetRowShowsCountAndExpiry() {
        let reset = LimitResetCredit(
            title: "Fable 초기화", count: 1,
            expiresAt: DateUtils.parseISO8601("2027-03-09T07:59:00+00:00"), description: "desc"
        )
        XCTAssertEqual(LimitResetRow.titleText(for: reset), "Fable 초기화 ×1")
        XCTAssertEqual(LimitResetRow.expiryText(for: reset, timeZone: Self.seoul), "~03/09(화) 16:59")
    }

    func testLimitResetRowSaysNoneWhenConfirmedEmpty() {
        let reset = LimitResetCredit(title: "Fable 초기화", count: 0, expiresAt: nil, description: "desc")
        XCTAssertEqual(LimitResetRow.titleText(for: reset), "Fable 초기화 없음")
        XCTAssertNil(LimitResetRow.expiryText(for: reset, timeZone: Self.seoul))
    }

    func testLimitResetRowShowsShortReasonWhenNotUsableNow() {
        let reset = LimitResetCredit(title: "Fable 초기화", count: 1, expiresAt: nil, description: "d", note: "일시 중지됨")
        XCTAssertEqual(LimitResetRow.titleText(for: reset), "Fable 초기화 ×1 · 일시 중지됨")
        XCTAssertEqual(reset.helpText, "d\n현재 상태: 일시 중지됨")
        let none = LimitResetCredit(title: "Fable 초기화", count: 0, expiresAt: nil, description: "d", note: "일시 중지됨")
        XCTAssertEqual(LimitResetRow.titleText(for: none), "Fable 초기화 없음")
        XCTAssertEqual(none.helpText, "d")
    }

    // MARK: Codex reset credits share the row

    func testCodexCreditsBecomeResetRowsGroupedByTitle() throws {
        let json = Data(#"{"availableCount":3,"credits":[{"id":"a","status":"available","expiresAt":1791080828,"title":null},{"id":"b","status":"available","expiresAt":1790000000,"title":null},{"id":"c","status":"used","expiresAt":1790000000,"title":null},{"id":"d","status":"available","expiresAt":null,"title":"Promo reset"},{"id":"e","status":"available","expiresAt":1700000000,"title":null}]}"#.utf8)
        let credits = try JSONDecoder().decode(UsageResetCredits.self, from: json)
        let rows = LimitResetCredit.codexRows(from: credits, now: Date(timeIntervalSince1970: 1_789_000_000))
        XCTAssertEqual(rows.map(\.title), ["전체 초기화", "Promo reset"])
        XCTAssertEqual(rows.map(\.count), [2, 1], "used and expired credits drop out")
        XCTAssertEqual(rows.first?.expiresAt, Date(timeIntervalSince1970: 1_790_000_000), "earliest expiry")
        XCTAssertNil(rows.last?.expiresAt)
        XCTAssertEqual(rows.first?.helpText, LimitResetCredit.codexDescription)
        XCTAssertEqual(LimitResetRow.titleText(for: rows[0]), "전체 초기화 ×2")
    }

    func testCodexCountWithoutDetailsAndZeroCredits() throws {
        let countOnly = try JSONDecoder().decode(UsageResetCredits.self, from: Data(#"{"availableCount":2,"credits":null}"#.utf8))
        let rows = LimitResetCredit.codexRows(from: countOnly, now: Date())
        XCTAssertEqual(rows.map(\.count), [2])
        XCTAssertNil(rows.first?.expiresAt)

        let none = try JSONDecoder().decode(UsageResetCredits.self, from: Data(#"{"availableCount":0,"credits":[]}"#.utf8))
        XCTAssertEqual(LimitResetRow.titleText(for: LimitResetCredit.codexRows(from: none, now: Date())[0]), "전체 초기화 없음")

        let codex = UsageData(
            service: .codex, fiveHourUsage: .zero, weeklyUsage: nil, lastUpdated: Date(), isAvailable: true,
            resetCredits: countOnly
        )
        XCTAssertEqual(codex.limitResetRows().map(\.count), [2])
        XCTAssertTrue(UsageData.mock(service: .claude).limitResetRows().isEmpty, "unknown resets show no row")
    }

    func testDetailPopoverWithLimitResetRowsKeepsHeaderAndFooter() {
        let viewModel = UsageViewModel(providers: [])
        let fable = NamedUsageMetric(
            label: "Fable", metric: UsageMetric(used: 47, total: 100, unit: .percent, resetTime: nil)
        )
        viewModel.usageData = [
            UsageData.mock(service: .claude).withExtraUsage([fable]).withLimitResets([
                LimitResetCredit(title: "Fable 초기화", count: 1, expiresAt: Date().addingTimeInterval(86_400), description: "d"),
                LimitResetCredit(title: "전체 초기화", count: 2, expiresAt: nil, description: "d", note: "일시 중지됨"),
                LimitResetCredit(title: "5시간 초기화", count: 0, expiresAt: nil, description: "d"),
            ]),
            UsageData.mock(service: .claude).withExtraUsage([fable]).withLimitResets([
                LimitResetCredit(title: "Fable 초기화", count: 0, expiresAt: nil, description: "d")
            ]),
            UsageData.mock(service: .codex),
        ]

        let rendered = renderPopover(viewModel: viewModel)
        let scrollView = waitForScrollViewLayout(in: rendered.hostingView)
        let fittingSize = waitForFittingSize(of: rendered.hostingView)
        guard let scrollView else { return XCTFail("Expected a scroll view") }

        XCTAssertEqual(
            scrollView.contentView.bounds.height,
            scrollView.documentView?.bounds.height ?? 0,
            accuracy: 1.0,
            "the extra reset lines fit without scrolling"
        )
        let scrollFrame = scrollView.convert(scrollView.bounds, to: rendered.hostingView)
        XCTAssertGreaterThan(fittingSize.height - scrollFrame.height, 80, "header and footer stay outside the list")

        withExtendedLifetime(rendered.window) {}
    }

    private func makeAccountUsage(label: String?, index: Int, fiveHourPct: Double) -> UsageData {
        UsageData(
            service: .claude,
            fiveHourUsage: UsageMetric(used: fiveHourPct * 100, total: 100, unit: .percent, resetTime: nil),
            weeklyUsage: nil,
            lastUpdated: Date(),
            isAvailable: true,
            accountLabel: label,
            accountIndex: index
        )
    }

    private func makeUsageRows(count: Int) -> [UsageData] {
        let services = ServiceType.allCases
        return (0..<count).map { index in
            UsageData.mock(service: services[index % services.count])
        }
    }

    private func renderPopover(
        viewModel: UsageViewModel,
        updater: UpdaterService = .shared
    ) -> (window: NSWindow, hostingView: NSHostingView<DetailPopoverView>) {
        let rootView = DetailPopoverView(viewModel: viewModel, updater: updater)
        let hostingView = NSHostingView(rootView: rootView)
        let frame = NSRect(x: 0, y: 0, width: DetailPopoverView.popoverWidth, height: 480)
        hostingView.frame = frame

        let window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        window.contentView = hostingView
        window.layoutIfNeeded()
        hostingView.layoutSubtreeIfNeeded()

        return (window, hostingView)
    }

    private func waitForScrollViewLayout(
        in hostingView: NSView,
        timeout: TimeInterval = 1.0
    ) -> NSScrollView? {
        let deadline = Date().addingTimeInterval(timeout)
        var previousSizes: (viewport: CGSize, document: CGSize)?

        while Date() < deadline {
            hostingView.layoutSubtreeIfNeeded()

            if let scrollView = findFirstScrollView(in: hostingView),
               let documentView = scrollView.documentView {
                let viewportSize = scrollView.contentView.bounds.size
                let documentSize = documentView.bounds.size

                if viewportSize.width > 0, viewportSize.height > 0,
                   documentSize.width > 0, documentSize.height > 0 {
                    if let previousSizes,
                       abs(previousSizes.viewport.width - viewportSize.width) < 0.5,
                       abs(previousSizes.viewport.height - viewportSize.height) < 0.5,
                       abs(previousSizes.document.width - documentSize.width) < 0.5,
                       abs(previousSizes.document.height - documentSize.height) < 0.5 {
                        return scrollView
                    }
                    previousSizes = (viewportSize, documentSize)
                }
            }

            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }

        XCTFail("Timed out waiting for scroll view layout to stabilize with non-zero dimensions.")
        return nil
    }

    /// Waits until the measured service list height settles and returns the content-fitting size.
    private func waitForFittingSize(of hostingView: NSView, timeout: TimeInterval = 1.0) -> NSSize {
        let deadline = Date().addingTimeInterval(timeout)
        var previousSize: NSSize?

        while Date() < deadline {
            hostingView.layoutSubtreeIfNeeded()
            let size = hostingView.fittingSize
            if let previousSize,
               abs(previousSize.width - size.width) < 0.5,
               abs(previousSize.height - size.height) < 0.5 {
                return size
            }
            previousSize = size
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }

        XCTFail("Timed out waiting for popover fitting size to stabilize.")
        return previousSize ?? .zero
    }

    private func findFirstScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        for child in view.subviews {
            if let match = findFirstScrollView(in: child) {
                return match
            }
        }
        return nil
    }

}
