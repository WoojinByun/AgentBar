import XCTest
@testable import AgentBar

final class ClaudeUsageProviderTests: XCTestCase {
    private var originalSecurityCLIRunner: (@Sendable (String, TimeInterval) -> String?)!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        ClaudeUsageProvider.resetTokenCache()
        originalSecurityCLIRunner = ClaudeUsageProvider.securityCLIRunner
    }

    override func tearDown() {
        MockURLProtocol.reset()
        ClaudeUsageProvider.resetTokenCache()
        ClaudeUsageProvider.securityCLIRunner = originalSecurityCLIRunner
        super.tearDown()
    }

    private func makeDefaultsSuite() -> UserDefaults {
        let suiteName = "AgentBarTests.ClaudeUsageProvider.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    func testFetchesUsageFromAPI() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {
            "five_hour": {"utilization": 19.0, "resets_at": "2026-02-14T18:00:01.107582+00:00"},
            "seven_day": {"utilization": 50.0, "resets_at": "2026-02-16T09:00:00.107602+00:00"}
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(usage.service, .claude)
        XCTAssertTrue(usage.isAvailable)
        XCTAssertEqual(usage.fiveHourUsage.unit, .percent)
        XCTAssertEqual(usage.fiveHourUsage.used, 19.0)
        XCTAssertEqual(usage.fiveHourUsage.total, 100)
        XCTAssertEqual(usage.weeklyUsage?.used, 50.0)
        XCTAssertEqual(usage.weeklyUsage?.total, 100)
    }

    func testParsesResetTimes() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {
            "five_hour": {"utilization": 5.0, "resets_at": "2026-02-14T18:00:01.107582+00:00"},
            "seven_day": {"utilization": 10.0, "resets_at": "2026-02-16T09:00:00.107602+00:00"}
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        XCTAssertNotNil(usage.fiveHourUsage.resetTime)
        XCTAssertNotNil(usage.weeklyUsage?.resetTime)

        // Verify reset time is in the future relative to the test fixture date
        let expectedFiveHour = DateUtils.parseISO8601("2026-02-14T18:00:01.107582+00:00")!
        XCTAssertEqual(
            usage.fiveHourUsage.resetTime!.timeIntervalSince1970,
            expectedFiveHour.timeIntervalSince1970,
            accuracy: 1
        )
    }

    func testPercentageCalculation() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {
            "five_hour": {"utilization": 85.0, "resets_at": null},
            "seven_day": {"utilization": 42.0, "resets_at": null}
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        // percentage = used / total = 85 / 100 = 0.85
        XCTAssertEqual(usage.fiveHourUsage.percentage, 0.85, accuracy: 0.001)
        XCTAssertEqual(usage.weeklyUsage!.percentage, 0.42, accuracy: 0.001)
    }

    func testUsesModelSpecificWindowsWhenAggregateKeysMissing() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {
            "five_hour_sonnet": {"utilization": 37.0, "resets_at": "2099-01-01T05:00:00Z"},
            "five_hour_opus": {"utilization": 22.0, "resets_at": "2099-01-01T04:30:00Z"},
            "seven_day_sonnet": {"utilization": 61.0, "resets_at": "2099-01-07T00:00:00Z"},
            "seven_day_opus": {"utilization": 55.0, "resets_at": "2099-01-06T00:00:00Z"}
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(usage.fiveHourUsage.used, 37.0)
        XCTAssertEqual(usage.weeklyUsage?.used, 61.0)
        XCTAssertNotNil(usage.fiveHourUsage.resetTime)
        XCTAssertNotNil(usage.weeklyUsage?.resetTime)
    }

    func testHandlesNullWindows() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {
            "five_hour": null,
            "seven_day": null
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(usage.fiveHourUsage.used, 0)
        XCTAssertEqual(usage.weeklyUsage?.used, 0)
        XCTAssertNil(usage.fiveHourUsage.resetTime)
    }

    func testUsesCachedValuesWhenWindowsTemporarilyMissing() async throws {
        let defaults = makeDefaultsSuite()
        let initial = """
        {
            "five_hour": {"utilization": 21.0, "resets_at": "2099-01-01T00:00:00Z"},
            "seven_day": {"utilization": 44.0, "resets_at": "2099-01-07T00:00:00Z"}
        }
        """
        MockURLProtocol.stubResponse(data: Data(initial.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let first = try await provider.fetchUsage()
        XCTAssertEqual(first.fiveHourUsage.used, 21.0)
        XCTAssertEqual(first.weeklyUsage?.used, 44.0)

        let missing = """
        {
            "five_hour": null,
            "seven_day": null
        }
        """
        MockURLProtocol.stubResponse(data: Data(missing.utf8), statusCode: 200)
        let second = try await provider.fetchUsage()

        XCTAssertEqual(second.fiveHourUsage.used, 21.0)
        XCTAssertEqual(second.weeklyUsage?.used, 44.0)
        XCTAssertNotNil(second.fiveHourUsage.resetTime)
        XCTAssertNotNil(second.weeklyUsage?.resetTime)
    }

    func testUsesCachedValuesWhenResponsePayloadIsUnexpected() async throws {
        let defaults = makeDefaultsSuite()
        defaults.set(26.0, forKey: "claudeUsageCache.fiveHour.used")
        defaults.set(100.0, forKey: "claudeUsageCache.fiveHour.total")
        defaults.set(Date(timeIntervalSinceNow: 3600).timeIntervalSince1970, forKey: "claudeUsageCache.fiveHour.resetTime")
        defaults.set(58.0, forKey: "claudeUsageCache.sevenDay.used")
        defaults.set(100.0, forKey: "claudeUsageCache.sevenDay.total")
        defaults.set(Date(timeIntervalSinceNow: 6 * 24 * 3600).timeIntervalSince1970, forKey: "claudeUsageCache.sevenDay.resetTime")

        MockURLProtocol.stubResponse(data: Data("[]".utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(usage.fiveHourUsage.used, 26.0)
        XCTAssertEqual(usage.weeklyUsage?.used, 58.0)
    }

    func testClearsExpiredCachedValuesWhenWindowsMissing() async throws {
        let defaults = makeDefaultsSuite()
        defaults.set(55.0, forKey: "claudeUsageCache.fiveHour.used")
        defaults.set(100.0, forKey: "claudeUsageCache.fiveHour.total")
        defaults.set(Date(timeIntervalSinceNow: -300).timeIntervalSince1970, forKey: "claudeUsageCache.fiveHour.resetTime")

        defaults.set(77.0, forKey: "claudeUsageCache.sevenDay.used")
        defaults.set(100.0, forKey: "claudeUsageCache.sevenDay.total")
        defaults.set(Date(timeIntervalSinceNow: -300).timeIntervalSince1970, forKey: "claudeUsageCache.sevenDay.resetTime")

        let missing = """
        {
            "five_hour": null,
            "seven_day": null
        }
        """
        MockURLProtocol.stubResponse(data: Data(missing.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(usage.fiveHourUsage.used, 0)
        XCTAssertEqual(usage.weeklyUsage?.used, 0)
    }

    func testPrefersNonExpiredCacheWhenAPIReturnsZeroWithoutReset() async throws {
        let defaults = makeDefaultsSuite()
        defaults.set(33.0, forKey: "claudeUsageCache.fiveHour.used")
        defaults.set(100.0, forKey: "claudeUsageCache.fiveHour.total")
        defaults.set(Date(timeIntervalSinceNow: 3600).timeIntervalSince1970, forKey: "claudeUsageCache.fiveHour.resetTime")

        let json = """
        {
            "five_hour": {"utilization": 0.0, "resets_at": null},
            "seven_day": null
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(usage.fiveHourUsage.used, 33.0)
    }

    func testClearsLegacyZeroCacheWithoutResetWhenWindowsMissing() async throws {
        let defaults = makeDefaultsSuite()
        defaults.set(0.0, forKey: "claudeUsageCache.fiveHour.used")
        defaults.set(100.0, forKey: "claudeUsageCache.fiveHour.total")
        defaults.removeObject(forKey: "claudeUsageCache.fiveHour.resetTime")

        let json = """
        {
            "five_hour": null,
            "seven_day": null
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        _ = try await provider.fetchUsage()
        XCTAssertNil(defaults.object(forKey: "claudeUsageCache.fiveHour.used"))
    }

    func testHandlesUnauthorized() async throws {
        let defaults = makeDefaultsSuite()
        MockURLProtocol.stubResponse(data: Data(), statusCode: 401)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "expired-token" },
            defaults: defaults
        )

        do {
            _ = try await provider.fetchUsage()
            XCTFail("Should have thrown")
        } catch {
            // Expected — unauthorized with no cache
        }
    }

    func testFallsBackToCacheOnAPIFailureWhenSevenDayCacheValid() async throws {
        let defaults = makeDefaultsSuite()
        // 5h cache expired, 7d cache still valid (reset in 3 days)
        defaults.set(15.0, forKey: "claudeUsageCache.fiveHour.used")
        defaults.set(100.0, forKey: "claudeUsageCache.fiveHour.total")
        defaults.set(Date(timeIntervalSinceNow: -3600).timeIntervalSince1970,
                     forKey: "claudeUsageCache.fiveHour.resetTime")

        defaults.set(42.0, forKey: "claudeUsageCache.sevenDay.used")
        defaults.set(100.0, forKey: "claudeUsageCache.sevenDay.total")
        defaults.set(Date(timeIntervalSinceNow: 3 * 24 * 3600).timeIntervalSince1970,
                     forKey: "claudeUsageCache.sevenDay.resetTime")

        MockURLProtocol.stubResponse(data: Data(), statusCode: 401)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "expired-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        // 5h expired → 0%, 7d cached → 42%
        XCTAssertEqual(usage.fiveHourUsage.used, 0)
        XCTAssertEqual(usage.weeklyUsage?.used, 42.0)
        XCTAssertNotNil(usage.weeklyUsage?.resetTime)
    }

    func testFallsBackToCacheOnMissingCredentials() async throws {
        let defaults = makeDefaultsSuite()
        defaults.set(30.0, forKey: "claudeUsageCache.sevenDay.used")
        defaults.set(100.0, forKey: "claudeUsageCache.sevenDay.total")
        defaults.set(Date(timeIntervalSinceNow: 2 * 24 * 3600).timeIntervalSince1970,
                     forKey: "claudeUsageCache.sevenDay.resetTime")

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { nil },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(usage.fiveHourUsage.used, 0)
        XCTAssertEqual(usage.weeklyUsage?.used, 30.0)
    }

    func testHandlesMissingCredentials() async {
        let defaults = makeDefaultsSuite()
        let provider = ClaudeUsageProvider(
            credentialProvider: { nil },
            defaults: defaults
        )

        let isConfigured = await provider.isConfigured()
        XCTAssertFalse(isConfigured)
    }

    func testSendsCorrectHeaders() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {"five_hour": {"utilization": 0, "resets_at": null}, "seven_day": null}
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)
        MockURLProtocol.onRequest = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer my-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "oauth-2025-04-20")
            XCTAssertEqual(request.url, ClaudeUsageProvider.usageURL)
            XCTAssertEqual(request.url?.query, "cedar_ember=1&skip_spend=1")
            XCTAssertEqual(
                request.value(forHTTPHeaderField: "User-Agent")?.hasPrefix("claude-cli/"), true,
                "limit-reset grants are only reported to Claude Code clients"
            )
        }

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "my-token" },
            defaults: defaults
        )

        _ = try await provider.fetchUsage()
    }

    // MARK: - security CLI token reading

    func testReadKeychainTokenViaCLICachesWithinTTL() {
        let credJSON = """
        {"claudeAiOauth":{"accessToken":"cached-token"}}
        """
        let counter = CLICounterBox()
        ClaudeUsageProvider.securityCLIRunner = { _, _ in
            counter.increment()
            return credJSON
        }

        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(ClaudeUsageProvider.readKeychainTokenViaCLI(now: now, cacheTTL: 60), "cached-token")
        XCTAssertEqual(ClaudeUsageProvider.readKeychainTokenViaCLI(now: now.addingTimeInterval(10), cacheTTL: 60), "cached-token")
        XCTAssertEqual(counter.value, 1, "Should only call CLI once within TTL")

        // After TTL expires, should call again
        XCTAssertEqual(ClaudeUsageProvider.readKeychainTokenViaCLI(now: now.addingTimeInterval(61), cacheTTL: 60), "cached-token")
        XCTAssertEqual(counter.value, 2)
    }

    func testReadKeychainTokenViaCLICachesNilOnFailure() {
        let counter = CLICounterBox()
        ClaudeUsageProvider.securityCLIRunner = { _, _ in
            counter.increment()
            return nil
        }

        let now = Date(timeIntervalSince1970: 2_000)
        XCTAssertNil(ClaudeUsageProvider.readKeychainTokenViaCLI(now: now, cacheTTL: 60))
        XCTAssertNil(ClaudeUsageProvider.readKeychainTokenViaCLI(now: now.addingTimeInterval(5), cacheTTL: 60))
        XCTAssertEqual(counter.value, 1)
    }

    // MARK: - Multiple accounts

    func testDefaultLoginUsesUnsuffixedKeychainService() {
        XCTAssertEqual(ClaudeAccount.defaultLogin.keychainServiceCandidates, ["Claude Code-credentials"])
        XCTAssertNil(ClaudeAccount.defaultLogin.resolvedConfigDir)
    }

    func testCustomConfigDirUsesHashedKeychainService() {
        let account = ClaudeAccount(configDir: "/Users/test/.claude-2/")
        XCTAssertEqual(account.resolvedConfigDir, "/Users/test/.claude-2")
        XCTAssertEqual(account.keychainServiceCandidates, [
            "Claude Code-credentials-2601a85c",
            "Claude Code-credentials-56a1affc",
        ])
    }

    func testTildeConfigDirExpandsToHome() {
        let account = ClaudeAccount(configDir: "~/.claude-2")
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude-2").standardizedFileURL.path
        XCTAssertEqual(account.resolvedConfigDir, expected)
    }

    func testReadKeychainTokenTriesServicesInOrder() {
        let calls = ServiceCallLog()
        ClaudeUsageProvider.securityCLIRunner = { service, _ in
            calls.append(service)
            return service == "second" ? #"{"claudeAiOauth":{"accessToken":"second-token"}}"# : nil
        }

        let token = ClaudeUsageProvider.readKeychainTokenViaCLI(
            services: ["first", "second", "third"],
            now: Date(timeIntervalSince1970: 3_000),
            cacheTTL: 60
        )

        XCTAssertEqual(token, "second-token")
        XCTAssertEqual(calls.values, ["first", "second"])
    }

    func testTokenCacheIsSeparatePerAccount() {
        ClaudeUsageProvider.securityCLIRunner = { service, _ in
            #"{"claudeAiOauth":{"accessToken":"token-\#(service)"}}"#
        }
        let now = Date(timeIntervalSince1970: 4_000)

        XCTAssertEqual(ClaudeUsageProvider.readKeychainTokenViaCLI(services: ["a"], now: now, cacheTTL: 60), "token-a")
        XCTAssertEqual(ClaudeUsageProvider.readKeychainTokenViaCLI(services: ["b"], now: now, cacheTTL: 60), "token-b")
    }

    func testUnsignedCustomAccountShowsLoginHint() async throws {
        let defaults = makeDefaultsSuite()
        let account = ClaudeAccount(label: "Work", configDir: "/Users/test/.claude-2")
        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { nil },
            defaults: defaults,
            account: account,
            accountIndex: 1
        )

        let isConfigured = await provider.isConfigured()
        XCTAssertTrue(isConfigured)
        let usage = try await provider.fetchUsage()
        XCTAssertEqual(usage.accountLabel, "Work")
        XCTAssertEqual(usage.accountIndex, 1)
        XCTAssertEqual(usage.shortName, "CC2")
        XCTAssertFalse(usage.showsFiveHourUsage)
        XCTAssertNil(usage.weeklyUsage)
        XCTAssertEqual(usage.statusMessage, "Not signed in. Run: CLAUDE_CONFIG_DIR=/Users/test/.claude-2 claude")
    }

    func testAccountsKeepSeparateUsageCaches() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {"five_hour": {"utilization": 40.0, "resets_at": "2099-01-01T00:00:00+00:00"}}
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)
        let second = ClaudeAccount(configDir: "/Users/test/.claude-2")
        let secondProvider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "token" },
            defaults: defaults,
            account: second,
            accountIndex: 1
        )
        _ = try await secondProvider.fetchUsage()

        XCTAssertNil(defaults.object(forKey: "claudeUsageCache.fiveHour.used"))
        XCTAssertEqual(defaults.double(forKey: "claudeUsageCache.\(second.id.uuidString).fiveHour.used"), 40)
    }

    func testAccountStoreDefaultsToDefaultLoginAndRoundTrips() {
        let defaults = makeDefaultsSuite()
        XCTAssertEqual(ClaudeAccountStore.load(defaults: defaults), [.defaultLogin])

        let accounts = [ClaudeAccount.defaultLogin, ClaudeAccount(label: "Side", configDir: "~/.claude-2")]
        ClaudeAccountStore.save(accounts, defaults: defaults)
        XCTAssertEqual(ClaudeAccountStore.load(defaults: defaults), accounts)
    }

    func testSingleUnlabeledAccountHasNoAccountLabel() {
        let provider = ClaudeUsageProvider(credentialProvider: { "token" })
        XCTAssertNil(provider.accountLabel)
        XCTAssertNil(provider.accountIndex)
    }

    func testExecuteSecurityCLICommandTimeoutForceKillsIfStillRunning() {
        var terminateCallCount = 0
        var forceTerminateCallCount = 0
        var waitTimeouts: [TimeInterval] = []
        let runtime = ClaudeUsageProvider.SecurityCLIProcessRuntime(
            run: {},
            waitForTermination: { timeout in
                waitTimeouts.append(timeout)
                return .timedOut
            },
            isRunning: { true },
            terminate: { terminateCallCount += 1 },
            forceTerminate: { forceTerminateCallCount += 1 },
            terminationStatus: { 0 },
            readOutput: { Data() }
        )

        let result = ClaudeUsageProvider.executeSecurityCLICommand(timeout: 0.05, runtime: runtime)

        XCTAssertNil(result)
        XCTAssertEqual(terminateCallCount, 1)
        XCTAssertEqual(forceTerminateCallCount, 1)
        XCTAssertEqual(waitTimeouts.count, 3)
        XCTAssertEqual(waitTimeouts[0], 0.05, accuracy: 0.0001)
        XCTAssertEqual(waitTimeouts[1], 0.25, accuracy: 0.0001)
        XCTAssertEqual(waitTimeouts[2], 0.25, accuracy: 0.0001)
    }

    func testExecuteSecurityCLICommandTimeoutDoesNotForceKillWhenTerminateStopsProcess() {
        var terminateCallCount = 0
        var forceTerminateCallCount = 0
        var waitTimeouts: [TimeInterval] = []
        var isRunningCheckCount = 0
        let runtime = ClaudeUsageProvider.SecurityCLIProcessRuntime(
            run: {},
            waitForTermination: { timeout in
                waitTimeouts.append(timeout)
                return .timedOut
            },
            isRunning: {
                defer { isRunningCheckCount += 1 }
                return isRunningCheckCount == 0
            },
            terminate: { terminateCallCount += 1 },
            forceTerminate: { forceTerminateCallCount += 1 },
            terminationStatus: { 0 },
            readOutput: { Data() }
        )

        let result = ClaudeUsageProvider.executeSecurityCLICommand(timeout: 0.05, runtime: runtime)

        XCTAssertNil(result)
        XCTAssertEqual(terminateCallCount, 1)
        XCTAssertEqual(forceTerminateCallCount, 0)
        XCTAssertEqual(waitTimeouts.count, 2)
        XCTAssertEqual(waitTimeouts[0], 0.05, accuracy: 0.0001)
        XCTAssertEqual(waitTimeouts[1], 0.25, accuracy: 0.0001)
    }

    func testExecuteSecurityCLICommandReturnsNilForNonZeroExitStatus() {
        let runtime = ClaudeUsageProvider.SecurityCLIProcessRuntime(
            run: {},
            waitForTermination: { _ in .success },
            isRunning: { false },
            terminate: {},
            terminationStatus: { 1 },
            readOutput: { Data("token".utf8) }
        )

        let result = ClaudeUsageProvider.executeSecurityCLICommand(timeout: 0.05, runtime: runtime)

        XCTAssertNil(result)
    }

    func testExecuteSecurityCLICommandReturnsNilForEmptyOutput() {
        let runtime = ClaudeUsageProvider.SecurityCLIProcessRuntime(
            run: {},
            waitForTermination: { _ in .success },
            isRunning: { false },
            terminate: {},
            terminationStatus: { 0 },
            readOutput: { Data("   \n\t".utf8) }
        )

        let result = ClaudeUsageProvider.executeSecurityCLICommand(timeout: 0.05, runtime: runtime)

        XCTAssertNil(result)
    }

    func testParseAccessTokenFromValidJSON() {
        let json = """
        {"claudeAiOauth":{"accessToken":"sk-ant-oauth-test-123"}}
        """
        XCTAssertEqual(ClaudeUsageProvider.parseAccessToken(from: json), "sk-ant-oauth-test-123")
    }

    func testParseAccessTokenFromInvalidJSON() {
        XCTAssertNil(ClaudeUsageProvider.parseAccessToken(from: "not json"))
        XCTAssertNil(ClaudeUsageProvider.parseAccessToken(from: "{}"))
        XCTAssertNil(ClaudeUsageProvider.parseAccessToken(from: "{\"other\":\"field\"}"))
    }

    // MARK: - Stale fallback, 429 backoff, reset detection

    private static let rateLimitedBody = Data(#"{"error":{"type":"rate_limit_error","message":"Rate limited. Please try again later."}}"#.utf8)

    private static func usageJSON(fiveHour: Double, sevenDay: Double) -> Data {
        Data("""
        {
            "five_hour": {"utilization": \(fiveHour), "resets_at": "2099-01-01T05:00:00.132413+00:00"},
            "seven_day": {"utilization": \(sevenDay), "resets_at": "2099-01-03T15:00:00.132435+00:00"}
        }
        """.utf8)
    }

    private func makeClockedProvider(defaults: UserDefaults, clock: TestClock) -> ClaudeUsageProvider {
        ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults,
            now: { clock.now() }
        )
    }

    func testRateLimitedFallbackKeepsLastSuccessTimeAndShowsStatus() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 86), statusCode: 200)
        let fresh = try await provider.fetchUsage()
        XCTAssertNil(fresh.statusMessage)

        clock.advance(by: 300)
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        let stale = try await provider.fetchUsage()

        XCTAssertEqual(stale.fiveHourUsage.used, 100)
        XCTAssertEqual(stale.weeklyUsage?.used, 86)
        XCTAssertEqual(stale.lastUpdated, fresh.lastUpdated)
        XCTAssertNotNil(stale.statusMessage)
    }

    func testRateLimitBacksOffExponentiallyAndResetsAfterSuccess() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 10, sevenDay: 20), statusCode: 200)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        // First 429: back off for the base interval; Retry-After 0 is not a usable hint.
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)

        clock.advance(by: 30)
        let skipped = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2, "poll inside the backoff window must not hit the API")
        XCTAssertEqual(skipped.weeklyUsage?.used, 20)
        XCTAssertNotNil(skipped.statusMessage)

        // Second consecutive 429 doubles the wait.
        clock.advance(by: 31)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 3)
        clock.advance(by: 90)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 3)

        // Success after the window clears the backoff state.
        clock.advance(by: 31)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 11, sevenDay: 21), statusCode: 200)
        let recovered = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 4)
        XCTAssertNil(recovered.statusMessage)
        XCTAssertEqual(recovered.weeklyUsage?.used, 21)

        // The next 429 starts again from the base interval.
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 5)
        clock.advance(by: 61)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 6)
    }

    func testRateLimitHonorsPositiveRetryAfter() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["Retry-After": "300"])
        do {
            _ = try await provider.fetchUsage()
            XCTFail("Should throw without a cache")
        } catch {}
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        clock.advance(by: 240)
        do {
            _ = try await provider.fetchUsage()
            XCTFail("Should throw without a cache")
        } catch {}
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        clock.advance(by: 61)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 5, sevenDay: 6), statusCode: 200)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
    }

    func testRateLimitBackoffIsPerAccountAndSurvivesProviderRebuild() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let other = ClaudeAccount(label: "work", configDir: "/tmp/agentbar-test-claude-work")

        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429)
        _ = try? await makeClockedProvider(defaults: defaults, clock: clock).fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        // Providers are rebuilt on settings changes; the backoff must persist.
        _ = try? await makeClockedProvider(defaults: defaults, clock: clock).fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        let otherProvider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "other-token" },
            defaults: defaults,
            account: other,
            now: { clock.now() }
        )
        _ = try? await otherProvider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
    }

    func testSingleZeroWithUnchangedResetKeepsCachedValue() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 86), statusCode: 200)
        _ = try await provider.fetchUsage()

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 0, sevenDay: 0), statusCode: 200)
        let gap = try await provider.fetchUsage()
        XCTAssertEqual(gap.fiveHourUsage.used, 100)
        XCTAssertEqual(gap.weeklyUsage?.used, 86)

        // An isolated zero followed by real usage leaves no pending reset behind.
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 86), statusCode: 200)
        _ = try await provider.fetchUsage()
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 0, sevenDay: 0), statusCode: 200)
        let secondGap = try await provider.fetchUsage()
        XCTAssertEqual(secondGap.weeklyUsage?.used, 86)
    }

    func testTwoConsecutiveZerosWithUnchangedResetAreAcceptedAsReset() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 86), statusCode: 200)
        _ = try await provider.fetchUsage()

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 0, sevenDay: 0), statusCode: 200)
        _ = try await provider.fetchUsage()
        clock.advance(by: 30)
        let reset = try await makeClockedProvider(defaults: defaults, clock: clock).fetchUsage()

        XCTAssertEqual(reset.fiveHourUsage.used, 0)
        XCTAssertEqual(reset.weeklyUsage?.used, 0)
        XCTAssertNotNil(reset.weeklyUsage?.resetTime)
    }

    func testNonZeroDropWithUnchangedResetIsAcceptedImmediately() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 86), statusCode: 200)
        _ = try await provider.fetchUsage()

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 41, sevenDay: 7), statusCode: 200)
        let dropped = try await provider.fetchUsage()
        XCTAssertEqual(dropped.fiveHourUsage.used, 41)
        XCTAssertEqual(dropped.weeklyUsage?.used, 7)
    }

    // MARK: - Model-scoped weekly limits (Fable)

    /// Shape observed from the live API on 2026-12-09: the Fable limit is only in `limits`.
    private static func scopedUsageJSON(
        fiveHour: Double = 36,
        sevenDay: Double = 75,
        fable: Double? = 17,
        fableResetsAt: String = "2099-01-03T15:00:00.305155+00:00"
    ) -> Data {
        let fableEntry = fable.map { """
            ,{"kind": "weekly_scoped", "group": "weekly", "percent": \($0), "severity": "normal",
              "resets_at": "\(fableResetsAt)",
              "scope": {"model": {"id": null, "display_name": "Fable"}, "surface": null},
              "is_active": false, "percent_precise": 16.2}
            """ } ?? ""
        return Data("""
        {
            "five_hour": {"utilization": \(fiveHour), "utilization_precise": 35.7, "resets_at": "2099-01-01T05:00:00.304970+00:00", "limit_dollars": null},
            "seven_day": {"utilization": \(sevenDay), "utilization_precise": 74.1, "resets_at": "2099-01-03T15:00:00.304990+00:00", "limit_dollars": null},
            "seven_day_opus": null,
            "seven_day_omelette": null,
            "extra_usage": {"is_enabled": false, "utilization": null},
            "limits": [
                {"kind": "session", "group": "session", "percent": \(fiveHour), "resets_at": "2099-01-01T05:00:00.304970+00:00", "scope": null},
                {"kind": "weekly_all", "group": "weekly", "percent": \(sevenDay), "resets_at": "2099-01-03T15:00:00.304990+00:00", "scope": null},
                {"kind": "weekly_scoped", "percent": 5, "scope": {"model": null, "surface": {"display_name": "Cowork"}}},
                {"kind": "mystery", "percent": "not a number"}
                \(fableEntry)
            ],
            "weekly_scoped_shares": [{"limit_index": 2, "used_percent_of_weekly": 9}]
        }
        """.utf8)
    }

    func testParsesModelScopedWeeklyLimitAsExtraRow() async throws {
        let defaults = makeDefaultsSuite()
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(), statusCode: 200)
        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(usage.fiveHourUsage.used, 36)
        XCTAssertEqual(usage.weeklyUsage?.used, 75, "the Fable limit must not fold into the overall 7d")
        XCTAssertEqual(usage.extraUsage.map(\.label), ["Fable"])
        let fable = try XCTUnwrap(usage.extraUsage.first?.metric)
        XCTAssertEqual(fable.used, 17)
        XCTAssertEqual(fable.unit, .percent)
        XCTAssertEqual(fable.resetTime, DateUtils.parseISO8601("2099-01-03T15:00:00.305155+00:00"))
    }

    func testResponseWithoutLimitsHasNoExtraRows() async throws {
        let defaults = makeDefaultsSuite()
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 1, sevenDay: 2), statusCode: 200)
        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()
        XCTAssertTrue(usage.extraUsage.isEmpty)
    }

    func testScopedLimitSurvivesRateLimitAndMissingEntry() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 40), statusCode: 200)
        _ = try await provider.fetchUsage()

        clock.advance(by: 300)
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        let stale = try await provider.fetchUsage()
        XCTAssertEqual(stale.extraUsage.first?.label, "Fable")
        XCTAssertEqual(stale.extraUsage.first?.metric.used, 40)

        // A response that briefly drops the entry keeps the cached row until its reset.
        clock.advance(by: 3600)
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: nil), statusCode: 200)
        let missing = try await provider.fetchUsage()
        XCTAssertEqual(missing.extraUsage.first?.metric.used, 40)
    }

    func testStatusLinePathRefreshesScopedLimitFromAPIAtMostEveryInterval() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 33, sevenDay: 12))
        let provider = makeStatusLineProvider(
            defaults: defaults, clock: clock, snapshot: box, scopedRefreshInterval: 300
        )
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fiveHour: 90, sevenDay: 90, fable: 17), statusCode: 200)

        let first = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(first.fiveHourUsage.used, 33, "5h/7d stay on the statusline values")
        XCTAssertEqual(first.weeklyUsage?.used, 12)
        XCTAssertEqual(first.extraUsage.first?.label, "Fable")
        XCTAssertEqual(first.extraUsage.first?.metric.used, 17)

        clock.advance(by: 60)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 34, sevenDay: 13)
        let cached = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1, "no scoped refresh inside the interval")
        XCTAssertEqual(cached.extraUsage.first?.metric.used, 17)

        clock.advance(by: 300)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 35, sevenDay: 14)
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 20), statusCode: 200)
        let refreshed = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
        XCTAssertEqual(refreshed.fiveHourUsage.used, 35)
        XCTAssertEqual(refreshed.extraUsage.first?.metric.used, 20)
    }

    func testStatusLineScopedRefreshFailureKeepsStatusLineDataWithoutNotice() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 33, sevenDay: 12))
        let provider = makeStatusLineProvider(
            defaults: defaults, clock: clock, snapshot: box, scopedRefreshInterval: 300
        )
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(usage.fiveHourUsage.used, 33)
        XCTAssertNil(usage.statusMessage)
        XCTAssertTrue(usage.extraUsage.isEmpty)

        // The failed fetch is retried after the 429 backoff (60s), not the full 5 minutes.
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 54), statusCode: 200)
        clock.advance(by: 30)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 33, sevenDay: 12)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1, "still inside the retry delay")

        clock.advance(by: 31)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 33, sevenDay: 12)
        let retried = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
        XCTAssertEqual(retried.extraUsage.first?.metric.used, 54)
    }

    // MARK: - Expired scoped limits and frugal API use

    /// 2033-05-18T03:33:20Z; the Fable reset below is one hour later.
    private static let nearFableReset = "2033-05-18T04:33:20+00:00"

    func testExpiredScopedLimitKeepsZeroRowWhileAPIUnavailable() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(
            data: Self.scopedUsageJSON(fable: 40, fableResetsAt: Self.nearFableReset), statusCode: 200
        )
        _ = try await provider.fetchUsage()

        // The Fable week rolls over while the API answers 429: like 5h/7d after their
        // reset, the row stays and shows 0% with no reset time instead of vanishing.
        clock.advance(by: 2 * 3600)
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        let stale = try await provider.fetchUsage()
        XCTAssertEqual(stale.weeklyUsage?.used, 75)
        XCTAssertEqual(stale.extraUsage.map(\.label), ["Fable"])
        XCTAssertEqual(stale.extraUsage.first?.metric.used, 0)
        XCTAssertNil(stale.extraUsage.first?.metric.resetTime)
        XCTAssertNotNil(stale.statusMessage)

        // The next successful answer restores the real value and its new reset.
        clock.advance(by: 120)
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 3), statusCode: 200)
        let recovered = try await provider.fetchUsage()
        XCTAssertEqual(recovered.extraUsage.first?.metric.used, 3)
        XCTAssertNotNil(recovered.extraUsage.first?.metric.resetTime)

        // Only a successful answer that no longer reports the limit removes the row
        // (once its cached value has expired).
        clock.advance(by: 120)
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 3, fableResetsAt: "2033-05-18T06:00:00+00:00"), statusCode: 200)
        _ = try await provider.fetchUsage()
        clock.advance(by: 3 * 3600)
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: nil), statusCode: 200)
        let dropped = try await provider.fetchUsage()
        XCTAssertTrue(dropped.extraUsage.isEmpty)
    }

    func testExpiredScopedLimitOnStatusLinePathShowsZeroWhenRefreshFails() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 8, sevenDay: 1))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box, scopedRefreshInterval: 1200)
        MockURLProtocol.stubResponse(
            data: Self.scopedUsageJSON(fable: 12, fableResetsAt: Self.nearFableReset), statusCode: 200
        )
        let first = try await provider.fetchUsage()
        XCTAssertEqual(first.extraUsage.first?.metric.used, 12)

        clock.advance(by: 2 * 3600)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 9, sevenDay: 1)
        MockURLProtocol.stubResponse(data: Data(), statusCode: 401)
        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
        XCTAssertEqual(usage.fiveHourUsage.used, 9)
        XCTAssertNil(usage.statusMessage)
        XCTAssertEqual(usage.extraUsage.map(\.label), ["Fable"])
        XCTAssertEqual(usage.extraUsage.first?.metric.used, 0)
        XCTAssertNil(usage.extraUsage.first?.metric.resetTime)
    }

    func testRecentStatusLineCacheIsShownWithoutAPIOrNotice() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let snapshotTime = clock.now()
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: snapshotTime, fiveHour: 8, sevenDay: 1))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)
        _ = try await provider.fetchUsage()

        // Between turns the snapshot ages out, but its values are still current: no API
        // call (which would add to the 429s) and no "Rate limited" notice even in backoff.
        defaults.set(clock.now().addingTimeInterval(3600).timeIntervalSince1970,
                     forKey: "claudeUsageCache.rateLimitedUntil")
        clock.advance(by: ClaudeUsageProvider.statusLineCacheGrace - 1)
        let recent = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
        XCTAssertEqual(recent.fiveHourUsage.used, 8)
        XCTAssertEqual(recent.weeklyUsage?.used, 1)
        XCTAssertEqual(recent.lastUpdated, snapshotTime)
        XCTAssertNil(recent.statusMessage)

        // Past the grace the API decides again; in backoff that is the stale notice.
        clock.advance(by: 2)
        let stale = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
        XCTAssertEqual(stale.weeklyUsage?.used, 1)
        XCTAssertNotNil(stale.statusMessage)
    }

    func testRecentAPIDataDoesNotSkipTheAPI() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: SnapshotBox(nil))
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 10, sevenDay: 20), statusCode: 200)
        _ = try await provider.fetchUsage()
        clock.advance(by: 120)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
    }

    func testScopedRefreshDefaultsToTwentyMinutesWithGrowingFailureRetry() async throws {
        XCTAssertEqual(ClaudeUsageProvider.scopedLimitsRefreshInterval, 20 * 60)
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(nil)
        let provider = makeStatusLineProvider(
            defaults: defaults, clock: clock, snapshot: box,
            scopedRefreshInterval: ClaudeUsageProvider.scopedLimitsRefreshInterval
        )
        func poll(after seconds: TimeInterval) async throws {
            clock.advance(by: seconds)
            box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 8, sevenDay: 1)
            _ = try await provider.fetchUsage()
        }

        // Server errors (not 429) retry after 60s, then 120s, 240s...
        MockURLProtocol.stubResponse(data: Data(), statusCode: 500)
        try await poll(after: 0)
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        try await poll(after: 61)
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
        try await poll(after: 119)
        XCTAssertEqual(MockURLProtocol.requestCount, 2, "second failure waits 120s")
        try await poll(after: 2)
        XCTAssertEqual(MockURLProtocol.requestCount, 3)
        try await poll(after: 239)
        XCTAssertEqual(MockURLProtocol.requestCount, 3, "third failure waits 240s")

        // A success resets the retry delay and the next refresh waits the full 20 minutes.
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 5), statusCode: 200)
        try await poll(after: 2)
        XCTAssertEqual(MockURLProtocol.requestCount, 4)
        try await poll(after: 19 * 60)
        XCTAssertEqual(MockURLProtocol.requestCount, 4)
        try await poll(after: 61)
        XCTAssertEqual(MockURLProtocol.requestCount, 5)
    }

    func testScopedRefreshesOfTwoAccountsAreSpacedApart() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let second = ClaudeAccount(label: "two", configDir: "/tmp/agentbar-test-claude-2")
        let orgs: [UUID: String] = [ClaudeAccount.defaultLoginID: "org-A", second.id: "org-B"]
        func provider(_ account: ClaudeAccount) -> ClaudeUsageProvider {
            ClaudeUsageProvider(
                session: MockURLProtocol.session(),
                credentialProvider: { "test-token" },
                defaults: defaults,
                account: account,
                now: { clock.now() },
                statusLineSnapshot: { account in
                    Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 1, sevenDay: 2, org: orgs[account.id])
                },
                accountOrganization: { orgs[$0.id] },
                scopedRefreshInterval: 1200
            )
        }
        MockURLProtocol.stubResponse(data: Self.scopedUsageJSON(fable: 5), statusCode: 200)

        // Both are due on the same poll; only the first one asks the API.
        _ = try await provider(.defaultLogin).fetchUsage()
        _ = try await provider(second).fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        clock.advance(by: ClaudeUsageProvider.scopedAccountSpacing + 1)
        _ = try await provider(.defaultLogin).fetchUsage()
        _ = try await provider(second).fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2, "the second account fetches on a later poll")
    }

    func testUnauthorizedTokenIsNotResentUntilItChangesOrTheDelayPasses() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 2_000_000_000))
        let token = TokenBox("old-token")
        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { token.value },
            defaults: defaults,
            now: { clock.now() }
        )
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 10, sevenDay: 20), statusCode: 200)
        _ = try await provider.fetchUsage()

        MockURLProtocol.stubResponse(data: Data(), statusCode: 401)
        clock.advance(by: 120)
        let rejected = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
        XCTAssertEqual(rejected.weeklyUsage?.used, 20)
        XCTAssertEqual(rejected.statusMessage, "Update failed — showing last known usage")
        XCTAssertFalse(String(describing: defaults.dictionaryRepresentation()).contains("old-token"),
                       "only a fingerprint of the token is stored")

        clock.advance(by: 120)
        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2, "the rejected token is not sent again")

        // Claude Code refreshed the login: the new token is tried right away.
        token.value = "new-token"
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 11, sevenDay: 21), statusCode: 200)
        let refreshed = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 3)
        XCTAssertEqual(refreshed.weeklyUsage?.used, 21)
        XCTAssertNil(refreshed.statusMessage)

        // The same token is retried after the delay in case the 401 was transient.
        MockURLProtocol.stubResponse(data: Data(), statusCode: 401)
        clock.advance(by: 120)
        _ = try? await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 4)
        clock.advance(by: ClaudeUsageProvider.rejectedTokenRetryDelay - 1)
        _ = try? await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 4)
        clock.advance(by: 2)
        _ = try? await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 5)
    }

    // MARK: - Statusline snapshots

    private static let statusLineNow = Date(timeIntervalSince1970: 2_000_000_000)
    private static let fiveHourReset = Date(timeIntervalSince1970: 4_070_926_800)
    private static let sevenDayReset = Date(timeIntervalSince1970: 4_071_085_200)

    /// `lastAPIResponseAt` defaults to `receivedAt`; `org` is the session's credential org.
    private static func statusLineSnapshot(
        receivedAt: Date,
        fiveHour: Double?,
        sevenDay: Double?,
        org: String? = "org-A",
        lastAPIResponseAt: Date? = nil
    ) -> ClaudeStatusLineSnapshot {
        ClaudeStatusLineSnapshot(
            receivedAt: receivedAt,
            configDir: nil,
            fiveHour: fiveHour.map { ClaudeStatusLineWindow(usedPercentage: $0, resetsAt: fiveHourReset) },
            sevenDay: sevenDay.map { ClaudeStatusLineWindow(usedPercentage: $0, resetsAt: sevenDayReset) },
            sessionID: "session-1",
            transcriptPath: "/tmp/session-1.jsonl",
            sessionOrganizationUUID: org,
            lastAPIResponseAt: lastAPIResponseAt ?? receivedAt
        )
    }

    private func makeStatusLineProvider(
        defaults: UserDefaults,
        clock: TestClock,
        snapshot: SnapshotBox,
        account: ClaudeAccount = .defaultLogin,
        accountOrg: String? = "org-A",
        scopedRefreshInterval: TimeInterval? = nil
    ) -> ClaudeUsageProvider {
        ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults,
            account: account,
            now: { clock.now() },
            statusLineSnapshot: { _ in snapshot.value },
            accountOrganization: { _ in accountOrg },
            scopedRefreshInterval: scopedRefreshInterval
        )
    }

    func testFreshStatusLineSnapshotSkipsUsageAPI() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(
            receivedAt: Self.statusLineNow.addingTimeInterval(-59), fiveHour: 33.3, sevenDay: 12
        ))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 90, sevenDay: 90), statusCode: 200)

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(MockURLProtocol.requestCount, 0, "a fresh statusline snapshot must not hit the API")
        XCTAssertEqual(usage.fiveHourUsage.used, 33.3)
        XCTAssertEqual(usage.fiveHourUsage.unit, .percent)
        XCTAssertEqual(usage.fiveHourUsage.resetTime, Self.fiveHourReset)
        XCTAssertEqual(usage.weeklyUsage?.used, 12)
        XCTAssertNil(usage.statusMessage)
        XCTAssertTrue(usage.isAvailable)
    }

    func testStaleStatusLineSnapshotFallsBackToUsageAPI() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(
            receivedAt: Self.statusLineNow.addingTimeInterval(-61), fiveHour: 33, sevenDay: 12
        ))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 44, sevenDay: 55), statusCode: 200)

        let usage = try await provider.fetchUsage()

        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(usage.fiveHourUsage.used, 44)
        XCTAssertEqual(usage.weeklyUsage?.used, 55)
    }

    func testMissingStatusLineSnapshotFallsBackToUsageAPI() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: SnapshotBox(nil))
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 44, sevenDay: 55), statusCode: 200)

        _ = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
    }

    func testStatusLineDropToZeroIsAcceptedImmediately() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(
            receivedAt: Self.statusLineNow.addingTimeInterval(-5), fiveHour: 100, sevenDay: 86
        ))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)

        _ = try await provider.fetchUsage()
        clock.advance(by: 60)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now().addingTimeInterval(-5), fiveHour: 0, sevenDay: 0)
        let reset = try await provider.fetchUsage()

        XCTAssertEqual(MockURLProtocol.requestCount, 0)
        XCTAssertEqual(reset.fiveHourUsage.used, 0)
        XCTAssertEqual(reset.weeklyUsage?.used, 0)
    }

    func testStatusLineRefreshesCacheForLaterAPIFallback() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let snapshotTime = Self.statusLineNow.addingTimeInterval(-10)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: snapshotTime, fiveHour: 61, sevenDay: 23))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)
        _ = try await provider.fetchUsage()

        // The snapshot's values are past the cache grace and the API is rate limited:
        // the stale notice must show the statusline values and observation time.
        clock.advance(by: ClaudeUsageProvider.statusLineCacheGrace + 1)
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        let stale = try await provider.fetchUsage()

        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(stale.fiveHourUsage.used, 61)
        XCTAssertEqual(stale.weeklyUsage?.used, 23)
        XCTAssertEqual(stale.lastUpdated, snapshotTime)
        XCTAssertNotNil(stale.statusMessage)
    }

    func testStatusLineSnapshotIsUsedEvenDuringAPIBackoff() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(nil)
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)

        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        _ = try? await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        clock.advance(by: 10)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 5, sevenDay: 6)
        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(usage.fiveHourUsage.used, 5)
        XCTAssertNil(usage.statusMessage)
    }

    func testIdleRerenderOfOldStatusLineDataIsNotTreatedAsFresh() async throws {
        // Changing statusLine.command (or a mode switch) re-renders idle sessions
        // with the rate limits of their last API response, hours ago.
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(
            receivedAt: clock.now(), fiveHour: nil, sevenDay: 79,
            lastAPIResponseAt: clock.now().addingTimeInterval(-4 * 3600)
        ))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 17), statusCode: 200)

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(usage.weeklyUsage?.used, 17)

        // A new API response in that session makes it fresh again.
        clock.advance(by: 60)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 100, sevenDay: 18)
        let fresh = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(fresh.weeklyUsage?.used, 18)
    }

    func testSnapshotFromOldLoginSessionIsIgnored() async throws {
        // Same config dir, but the session still runs under the previous login's org.
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 1, sevenDay: 79, org: "org-old"))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box, accountOrg: "org-A")
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 30, sevenDay: 17), statusCode: 200)

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)
        XCTAssertEqual(usage.weeklyUsage?.used, 17)
    }

    func testSnapshotFromCurrentLoginSessionIsUsed() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 30, sevenDay: 18, org: "org-new"))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box, accountOrg: "org-new")

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
        XCTAssertEqual(usage.weeklyUsage?.used, 18)
    }

    func testSnapshotWithUnknownIdentityIsIgnored() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 30, sevenDay: 17), statusCode: 200)

        let noSessionOrg = makeStatusLineProvider(
            defaults: defaults, clock: clock,
            snapshot: SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 1, sevenDay: 2, org: nil))
        )
        _ = try await noSessionOrg.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        let noAccountOrg = makeStatusLineProvider(
            defaults: makeDefaultsSuite(), clock: clock,
            snapshot: SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 1, sevenDay: 2)),
            accountOrg: nil
        )
        _ = try await noAccountOrg.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
    }

    func testSnapshotMissingAWindowThatTheCacheStillHoldsFallsBackToAPI() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(nil)
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)

        // The API reports a live 5h window...
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 17), statusCode: 200)
        _ = try await provider.fetchUsage()

        // ...so a snapshot without five_hour would mix sources; use the API instead.
        clock.advance(by: 60)
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: nil, sevenDay: 20)
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 100, sevenDay: 21), statusCode: 200)
        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 2)
        XCTAssertEqual(usage.weeklyUsage?.used, 21)
        XCTAssertEqual(usage.fiveHourUsage.used, 100)
    }

    func testSnapshotMissingAWindowWithNoLiveCacheShowsZeroForIt() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: nil, sevenDay: 20))
        let provider = makeStatusLineProvider(defaults: defaults, clock: clock, snapshot: box)

        let usage = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
        XCTAssertEqual(usage.fiveHourUsage.used, 0)
        XCTAssertNil(usage.fiveHourUsage.resetTime)
        XCTAssertEqual(usage.weeklyUsage?.used, 20)
    }

    func testTwoAccountsWithSimultaneousSnapshotsStayIndependent() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let second = ClaudeAccount(label: "two", configDir: "/tmp/agentbar-test-claude-2")
        let snapshots: [UUID: ClaudeStatusLineSnapshot] = [
            ClaudeAccount.defaultLoginID: Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 10, sevenDay: 11, org: "org-A"),
            second.id: Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 55, sevenDay: 8, org: "org-B")
        ]
        let orgs: [UUID: String] = [ClaudeAccount.defaultLoginID: "org-A", second.id: "org-B"]
        func provider(_ account: ClaudeAccount) -> ClaudeUsageProvider {
            ClaudeUsageProvider(
                session: MockURLProtocol.session(),
                credentialProvider: { "test-token" },
                defaults: defaults,
                account: account,
                now: { clock.now() },
                statusLineSnapshot: { snapshots[$0.id] },
                accountOrganization: { orgs[$0.id] },
                scopedRefreshInterval: nil
            )
        }

        let first = try await provider(.defaultLogin).fetchUsage()
        let other = try await provider(second).fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, 0)
        XCTAssertEqual(first.fiveHourUsage.used, 10)
        XCTAssertEqual(other.fiveHourUsage.used, 55)

        // Each account's cache holds its own values afterwards.
        clock.advance(by: 120)
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429)
        let firstStale = try await provider(.defaultLogin).fetchUsage()
        let otherStale = try await provider(second).fetchUsage()
        XCTAssertEqual(firstStale.weeklyUsage?.used, 11)
        XCTAssertEqual(otherStale.weeklyUsage?.used, 8)

        // A session of the second account's org is never used for the first one.
        let crossed = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: makeDefaultsSuite(),
            account: .defaultLogin,
            now: { clock.now() },
            statusLineSnapshot: { _ in snapshots[second.id] },
            accountOrganization: { _ in "org-A" }
        )
        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 12, sevenDay: 13), statusCode: 200)
        let crossedUsage = try await crossed.fetchUsage()
        XCTAssertEqual(crossedUsage.fiveHourUsage.used, 12)
    }

    func testIgnoresExtraFields() async throws {
        let defaults = makeDefaultsSuite()
        let json = """
        {
            "five_hour": {"utilization": 19.0, "resets_at": "2026-02-14T18:00:01+00:00"},
            "seven_day": {"utilization": 50.0, "resets_at": "2026-02-16T09:00:00+00:00"},
            "seven_day_opus": null,
            "seven_day_sonnet": {"utilization": 3.0, "resets_at": "2026-02-17T00:00:00+00:00"},
            "iguana_necktie": null,
            "extra_usage": {"is_enabled": true, "monthly_limit": 5000}
        }
        """
        MockURLProtocol.stubResponse(data: Data(json.utf8), statusCode: 200)

        let provider = ClaudeUsageProvider(
            session: MockURLProtocol.session(),
            credentialProvider: { "test-token" },
            defaults: defaults
        )

        let usage = try await provider.fetchUsage()

        // Should decode successfully ignoring unknown keys
        XCTAssertEqual(usage.fiveHourUsage.used, 19.0)
        XCTAssertEqual(usage.weeklyUsage?.used, 50.0)
    }

    // MARK: - Limit resets ("Fable 초기화")

    /// `cedar_ember` block as the live API returned it on 2026-12-16 (ids and labels anonymized).
    private static func limitResetJSON(
        grantsLeft: [Int] = [0, 0, 1],
        endsAt: String = "2027-03-09T07:59:00+00:00",
        eligible: Bool = true,
        ineligibleReason: String? = nil
    ) -> Data {
        let grants = grantsLeft.enumerated().map { index, left in
            """
            {"id": "launch-fable-\(index)", "label": "Model launch: Fable reset \(index)",
             "resets_total": 1, "resets_left": \(left),
             "starts_at": "2026-11-09T18:00:00+00:00", "ends_at": "\(endsAt)",
             "clears": ["five_hour", "seven_day_overage_included"], "paused": false,
             "usable_now": \(left > 0), "use_requires_limit": false,
             "percent_used": {"five_hour": 27, "seven_day_overage_included": 47, "seven_day": 72},
             "blocking": [], "arm": null, "type": "full",
             "unavailable_reason": \(left > 0 ? "null" : "\"unavailable\""), "gives_back_weekly": true}
            """
        }.joined(separator: ",")
        let reason = ineligibleReason.map { "\"\($0)\"" } ?? "null"
        return Data("""
        {
            "five_hour": {"utilization": 26.0, "resets_at": "2099-01-01T05:00:00+00:00"},
            "seven_day": {"utilization": 72.0, "resets_at": "2099-01-03T15:00:00+00:00"},
            "cedar_ember": {
                "eligible": \(eligible), "ineligible_reason": \(reason), "at_limit": false,
                "exhausted": [], "grants": [\(grants)], "next_grant_id": null,
                "weekly_resets_at": "2099-01-03T15:00:00+00:00", "cooldown_until": null,
                "event_props": {"surface": "claude_code_cli", "tier": "claude_team"}, "paused_held": false
            },
            "limits": [
                {"kind": "weekly_scoped", "group": "weekly", "percent": 47, "resets_at": "2099-01-03T15:00:00+00:00",
                 "scope": {"model": {"id": null, "display_name": "Fable"}, "surface": null}, "scope_key": "fable"}
            ]
        }
        """.utf8)
    }

    private static let fableResetDescription =
        "5시간 한도와 Fable 허용량을 다시 채우고, 주간 한도에서 차감된 Fable 사용분을 되돌려 드립니다. 주간 사용량 전체가 초기화되지는 않습니다."

    func testParsesAvailableLimitReset() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 1_797_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)
        MockURLProtocol.stubResponse(data: Self.limitResetJSON(), statusCode: 200)

        let usage = try await provider.fetchUsage()

        let resets = try XCTUnwrap(usage.limitResets)
        XCTAssertEqual(resets.count, 1, "grants of one kind share a row")
        let reset = try XCTUnwrap(resets.first)
        XCTAssertEqual(reset.title, "Fable 초기화")
        XCTAssertEqual(reset.count, 1, "only grants with resets left count")
        XCTAssertEqual(reset.expiresAt, DateUtils.parseISO8601("2027-03-09T07:59:00+00:00"))
        XCTAssertEqual(reset.description, Self.fableResetDescription)
        XCTAssertNil(reset.note)
        XCTAssertTrue(reset.isAvailable)
    }

    func testAccountWithOnlyUsedGrantsConfirmsNoReset() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 1_797_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)
        MockURLProtocol.stubResponse(data: Self.limitResetJSON(grantsLeft: [0]), statusCode: 200)

        let fetched1 = try await provider.fetchUsage().limitResets
        XCTAssertEqual(fetched1?.count, 1)
        let reset = try XCTUnwrap(fetched1?.first)
        XCTAssertEqual(reset.count, 0)
        XCTAssertFalse(reset.isAvailable)
        XCTAssertEqual(reset.title, "Fable 초기화")
        XCTAssertNil(reset.expiresAt)

        // No grants at all is also a confirmed "none", without a model name.
        clock.advance(by: 120)
        MockURLProtocol.stubResponse(data: Self.limitResetJSON(grantsLeft: []), statusCode: 200)
        let fetched2 = try await provider.fetchUsage().limitResets
        XCTAssertEqual(fetched2?.map(\.title), ["한도 초기화"])
        XCTAssertEqual(fetched2?.first?.count, 0)
    }

    func testLimitResetUnknownWithoutBlockOrForOtherSurface() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Date(timeIntervalSince1970: 1_797_000_000))
        let provider = makeClockedProvider(defaults: defaults, clock: clock)

        MockURLProtocol.stubResponse(data: Self.usageJSON(fiveHour: 1, sevenDay: 2), statusCode: 200)
        let fetched3 = try await provider.fetchUsage().limitResets
        XCTAssertNil(fetched3, "no block: unknown, not none")

        clock.advance(by: 120)
        MockURLProtocol.stubResponse(
            data: Self.limitResetJSON(grantsLeft: [], eligible: false, ineligibleReason: "surface"), statusCode: 200
        )
        let fetched4 = try await provider.fetchUsage().limitResets
        XCTAssertNil(fetched4, "a withheld block says nothing about the account")
    }

    func testLimitResetCacheSurvivesWithheldBlockFailuresAndStatusLinePolls() async throws {
        let defaults = makeDefaultsSuite()
        let clock = TestClock(Self.statusLineNow)
        let box = SnapshotBox(nil)
        let provider = makeStatusLineProvider(
            defaults: defaults, clock: clock, snapshot: box, scopedRefreshInterval: 1200
        )
        MockURLProtocol.stubResponse(
            data: Self.limitResetJSON(endsAt: "2099-03-09T07:59:00+00:00"), statusCode: 200
        )
        let fetched5 = try await provider.fetchUsage().limitResets
        XCTAssertEqual(fetched5?.first?.count, 1)
        XCTAssertEqual(MockURLProtocol.requestCount, 1)

        // A withheld or missing block keeps the last known grants.
        clock.advance(by: 120)
        MockURLProtocol.stubResponse(
            data: Self.limitResetJSON(grantsLeft: [], eligible: false, ineligibleReason: "surface"), statusCode: 200
        )
        let fetched6 = try await provider.fetchUsage().limitResets
        XCTAssertEqual(fetched6?.first?.count, 1)

        // 429 fallback still shows it.
        clock.advance(by: 120)
        MockURLProtocol.stubResponse(data: Self.rateLimitedBody, statusCode: 429, headers: ["retry-after": "0"])
        let stale = try await provider.fetchUsage()
        XCTAssertNotNil(stale.statusMessage)
        XCTAssertEqual(stale.limitResets?.first?.count, 1)

        // Statusline polls cost no request and keep the cached reset.
        let requestsBefore = MockURLProtocol.requestCount
        box.value = Self.statusLineSnapshot(receivedAt: clock.now(), fiveHour: 30, sevenDay: 70)
        let fromStatusLine = try await provider.fetchUsage()
        XCTAssertEqual(MockURLProtocol.requestCount, requestsBefore, "no extra request for limit resets")
        XCTAssertEqual(fromStatusLine.limitResets?.first?.count, 1)
        XCTAssertEqual(fromStatusLine.limitResets?.map(\.title), ["Fable 초기화"])
    }

    // MARK: Per-kind limit resets

    private static let resetNow = Date(timeIntervalSince1970: 1_797_000_000) // 2026-12-12

    private static func grant(
        _ id: String, left: Int, endsAt: String? = "2027-03-09T07:59:00+00:00",
        clears: [String]? = ["five_hour", "seven_day_overage_included"], label: String? = nil,
        givesBackWeekly: Bool? = true, usableNow: Bool? = nil, reason: String? = nil,
        paused: Bool? = false, requiresLimit: Bool? = false
    ) -> ClaudeLimitResetStatus.Grant {
        ClaudeLimitResetStatus.Grant(
            id: id, label: label, resets_left: left, ends_at: endsAt, clears: clears, type: "full",
            gives_back_weekly: givesBackWeekly, use_requires_limit: requiresLimit,
            usable_now: usableNow ?? (left > 0), unavailable_reason: reason ?? (left > 0 ? nil : "unavailable"),
            paused: paused
        )
    }

    /// Live C1 shape on 2026-12-16 (ids anonymized): three Fable launch grants, one left.
    func testLiveFableGrantsShareOneRow() throws {
        let json = Data("""
        [{"id": "launch-xxxx-fable", "label": "New model launch: one Fable reset for Max, Team Premium and Enterprise Premium",
          "resets_total": 1, "resets_left": 0, "starts_at": "2026-11-09T18:00:00+00:00", "ends_at": "2027-03-09T07:59:00+00:00",
          "clears": ["five_hour", "seven_day_overage_included"], "paused": false, "usable_now": false, "use_requires_limit": false,
          "percent_used": {"five_hour": 19, "seven_day_overage_included": 47, "seven_day": 79}, "blocking": [], "arm": null,
          "type": "full", "unavailable_reason": "unavailable", "gives_back_weekly": true},
         {"id": "launch-xxxx-fable-12mo", "label": "New model launch: one more Fable reset at 12 months' tenure",
          "resets_total": 1, "resets_left": 0, "ends_at": "2027-03-09T07:59:00+00:00",
          "clears": ["five_hour", "seven_day_overage_included"], "paused": false, "usable_now": false,
          "use_requires_limit": false, "blocking": [], "type": "full", "unavailable_reason": "unavailable", "gives_back_weekly": true},
         {"id": "launch-xxxx-fable-6mo", "label": "New model launch: one more Fable reset at 6 months' tenure",
          "resets_total": 1, "resets_left": 1, "ends_at": "2027-03-09T07:59:00+00:00",
          "clears": ["five_hour", "seven_day_overage_included"], "paused": false, "usable_now": true,
          "use_requires_limit": false, "blocking": [{"limit": "five_hour"}], "type": "full", "unavailable_reason": null,
          "gives_back_weekly": true}]
        """.utf8)
        let grants = try JSONDecoder().decode([ClaudeLimitResetStatus.Grant].self, from: json)
        XCTAssertEqual(grants.count, 3, "an unexpected blocking[] shape must not drop the grant")

        let rows = ClaudeUsageProvider.limitResets(from: grants, modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(rows, [LimitResetCredit(
            title: "Fable 초기화", count: 1, expiresAt: DateUtils.parseISO8601("2027-03-09T07:59:00+00:00"),
            description: Self.fableResetDescription
        )])
    }

    /// Live C1 on 2026-12-22 (ids anonymized): a December full reset next to the Fable
    /// launch grants. The Claude app lists "전체 초기화" and "Fable 초기화" separately.
    private static let liveFullAndFableJSON = """
    [{"id": "full-reset-xxxx", "label": "One full limit reset (December 2026)", "resets_total": 1, "resets_left": 1,
      "starts_at": "2026-12-21T19:00:00+00:00", "ends_at": "2026-12-25T07:59:00+00:00",
      "clears": ["five_hour", "seven_day", "seven_day_overage_included", "seven_day_oauth_apps", "seven_day_cowork"],
      "paused": false, "usable_now": true, "use_requires_limit": false,
      "percent_used": {"five_hour": 10, "seven_day": 38, "seven_day_overage_included": 29}, "blocking": [], "arm": null,
      "type": "full", "unavailable_reason": null, "gives_back_weekly": false},
     {"id": "launch-xxxx-fable", "label": "New model launch: one Fable reset for Max, Team Premium and Enterprise Premium",
      "resets_total": 1, "resets_left": 0, "starts_at": "2026-11-09T18:00:00+00:00", "ends_at": "2027-03-09T07:59:00+00:00",
      "clears": ["five_hour", "seven_day_overage_included"], "paused": false, "usable_now": false, "use_requires_limit": false,
      "percent_used": {"five_hour": 10, "seven_day_overage_included": 29, "seven_day": 38}, "blocking": [], "arm": null,
      "type": "full", "unavailable_reason": "unavailable", "gives_back_weekly": true},
     {"id": "launch-xxxx-fable-12mo", "label": "New model launch: one more Fable reset at 12 months' tenure",
      "resets_total": 1, "resets_left": 0, "starts_at": "2026-11-09T18:00:00+00:00", "ends_at": "2027-03-09T07:59:00+00:00",
      "clears": ["five_hour", "seven_day_overage_included"], "paused": false, "usable_now": false, "use_requires_limit": false,
      "blocking": [], "arm": null, "type": "full", "unavailable_reason": "unavailable", "gives_back_weekly": true},
     {"id": "launch-xxxx-fable-6mo", "label": "New model launch: one more Fable reset at 6 months' tenure",
      "resets_total": 1, "resets_left": 1, "starts_at": "2026-11-09T18:00:00+00:00", "ends_at": "2027-03-09T07:59:00+00:00",
      "clears": ["five_hour", "seven_day_overage_included"], "paused": false, "usable_now": true, "use_requires_limit": false,
      "blocking": [], "arm": null, "type": "full", "unavailable_reason": null, "gives_back_weekly": true}]
    """

    private static let fullResetDescription = "5시간 한도와 주간 한도(Fable 포함)를 모두 다시 채웁니다."

    func testLiveFullResetAndFableResetGetSeparateRows() throws {
        let grants = try JSONDecoder().decode(
            [ClaudeLimitResetStatus.Grant].self, from: Data(Self.liveFullAndFableJSON.utf8)
        )
        let rows = ClaudeUsageProvider.limitResets(from: grants, modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(rows, [
            LimitResetCredit(
                title: "전체 초기화", count: 1, expiresAt: DateUtils.parseISO8601("2026-12-25T07:59:00+00:00"),
                description: Self.fullResetDescription
            ),
            LimitResetCredit(
                title: "Fable 초기화", count: 1, expiresAt: DateUtils.parseISO8601("2027-03-09T07:59:00+00:00"),
                description: Self.fableResetDescription
            ),
        ])

        // Live C2 the same day: the full reset left, its only Fable grant used.
        let c2 = ClaudeUsageProvider.limitResets(from: Array(grants.prefix(2)), modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(c2.map(\.title), ["전체 초기화", "Fable 초기화"])
        XCTAssertEqual(c2.map(\.count), [1, 0], "Fable 초기화 없음 stays next to the full reset")

        // After the full reset expires only the Fable row is left.
        let later = ClaudeUsageProvider.limitResets(
            from: grants, modelNames: ["Fable"], now: DateUtils.parseISO8601("2026-12-26T00:00:00+00:00")!
        )
        XCTAssertEqual(later.map(\.title), ["Fable 초기화"])
    }

    func testKindsSharingATitleKeepUniqueRowIDs() {
        let rows = ClaudeUsageProvider.limitResets(from: [
            Self.grant("session-a", left: 1, clears: ["five_hour"], givesBackWeekly: false),
            Self.grant("session-b", left: 1, clears: ["five_hour"], givesBackWeekly: false,
                       usableNow: false, reason: "needs_limit", requiresLimit: true),
        ], modelNames: [], now: Self.resetNow)
        XCTAssertEqual(rows.map(\.title), ["5시간 초기화", "5시간 초기화"])
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
    }

    func testFiveHourAndWeeklyGrantsGetTheirOwnTitlesAndDescriptions() {
        let rows = ClaudeUsageProvider.limitResets(from: [
            Self.grant("weekly-1", left: 1, endsAt: "2027-01-31T00:00:00+00:00",
                       clears: ["five_hour", "seven_day"], label: "Weekly reset", givesBackWeekly: false),
            Self.grant("session-1", left: 2, endsAt: nil, clears: ["five_hour"], givesBackWeekly: false),
            Self.grant("other-1", left: 1, clears: ["seven_day_cowork"], givesBackWeekly: false),
        ], modelNames: ["Fable"], now: Self.resetNow)

        XCTAssertEqual(rows.map(\.title), ["전체 초기화", "5시간 초기화", "한도 초기화"])
        XCTAssertEqual(rows.map(\.count), [1, 2, 1])
        XCTAssertEqual(rows[0].expiresAt, DateUtils.parseISO8601("2027-01-31T00:00:00+00:00"))
        XCTAssertNil(rows[1].expiresAt)
        XCTAssertEqual(rows[0].description, "5시간 한도와 주간 한도를 모두 다시 채웁니다.")
        XCTAssertEqual(rows[1].description, "5시간 한도를 다시 채웁니다. 주간 사용량 전체가 초기화되지는 않습니다.")
        XCTAssertEqual(rows[2].description, "사용 한도를 다시 채웁니다. 주간 사용량 전체가 초기화되지는 않습니다.")
    }

    func testMixedKindsKeepFableZeroRowNextToOtherKind() {
        let rows = ClaudeUsageProvider.limitResets(from: [
            Self.grant("launch-fable", left: 0),
            Self.grant("weekly-1", left: 1, clears: ["five_hour", "seven_day"], givesBackWeekly: false),
            Self.grant("launch-opus", left: 1, clears: ["five_hour", "seven_day_opus"]),
        ], modelNames: ["Fable"], now: Self.resetNow)

        XCTAssertEqual(rows.map(\.title), ["전체 초기화", "Fable 초기화", "Opus 초기화"], "full reset first")
        XCTAssertEqual(rows.map(\.count), [1, 0, 1])
        XCTAssertNil(rows[1].expiresAt, "a kind with none left shows no expiry")
        XCTAssertEqual(
            rows[2].description,
            "5시간 한도와 Opus 허용량을 다시 채우고, 주간 한도에서 차감된 Opus 사용분을 되돌려 드립니다. 주간 사용량 전체가 초기화되지는 않습니다."
        )
    }

    func testExpiredGrantsDropOut() {
        let grants = [
            Self.grant("launch-fable-a", left: 1, endsAt: "2027-03-09T07:59:00+00:00"),
            Self.grant("launch-fable-b", left: 2, endsAt: "2027-06-01T00:00:00+00:00"),
            Self.grant("weekly-old", left: 1, endsAt: "2026-12-01T00:00:00+00:00",
                       clears: ["five_hour", "seven_day"], givesBackWeekly: false),
        ]
        let before = ClaudeUsageProvider.limitResets(from: grants, modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(before.map(\.title), ["Fable 초기화"], "the expired weekly grant has no row")
        XCTAssertEqual(before.first?.count, 3)
        XCTAssertEqual(before.first?.expiresAt, DateUtils.parseISO8601("2027-03-09T07:59:00+00:00"), "earliest expiry")

        let after = ClaudeUsageProvider.limitResets(
            from: grants, modelNames: ["Fable"], now: DateUtils.parseISO8601("2027-04-01T00:00:00+00:00")!
        )
        XCTAssertEqual(after.first?.count, 2)
        XCTAssertEqual(after.first?.expiresAt, DateUtils.parseISO8601("2027-06-01T00:00:00+00:00"))

        let allGone = ClaudeUsageProvider.limitResets(
            from: grants, modelNames: ["Fable"], now: DateUtils.parseISO8601("2027-07-01T00:00:00+00:00")!
        )
        XCTAssertEqual(allGone.map(\.title), ["한도 초기화"])
        XCTAssertEqual(allGone.first?.count, 0)
    }

    func testUnusableGrantGetsShortReason() {
        let blocked = ClaudeUsageProvider.limitResets(from: [
            Self.grant("launch-fable", left: 1, usableNow: false, reason: "blocked_seven_day"),
        ], modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(blocked.first?.note, "주간 한도 도달로 사용 불가")
        XCTAssertEqual(
            blocked.first?.helpText,
            Self.fableResetDescription + "\n현재 상태: 주간 한도 도달로 사용 불가"
        )

        let paused = ClaudeUsageProvider.limitResets(from: [
            Self.grant("launch-fable", left: 1, usableNow: false, paused: true),
        ], modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(paused.first?.note, "일시 중지됨")

        let needsLimit = ClaudeUsageProvider.limitResets(from: [
            Self.grant("session-1", left: 1, clears: ["five_hour"], givesBackWeekly: false,
                       usableNow: false, reason: "needs_limit", requiresLimit: true),
        ], modelNames: [], now: Self.resetNow)
        XCTAssertEqual(needsLimit.first?.note, "한도 도달 시 사용 가능")
        XCTAssertEqual(
            needsLimit.first?.description,
            "5시간 한도를 다시 채웁니다. 주간 사용량 전체가 초기화되지는 않습니다. 한도에 도달했을 때만 사용할 수 있습니다."
        )

        // One usable grant of the kind is enough; a used-up kind has no reason line.
        let mixed = ClaudeUsageProvider.limitResets(from: [
            Self.grant("a", left: 1, usableNow: false, reason: "blocked_other"),
            Self.grant("b", left: 1),
            Self.grant("weekly", left: 0, clears: ["seven_day"], givesBackWeekly: false),
        ], modelNames: ["Fable"], now: Self.resetNow)
        XCTAssertEqual(mixed.map(\.note), [nil, nil])
    }

    func testGrantCachedBeforeClearsWereKeptStillNamesModel() throws {
        // v0.8 cached only id/label/resets_left/ends_at.
        let cached = Data(#"[{"id":"launch-xxxx-fable-6mo","label":"New model launch","resets_left":1,"ends_at":"2027-03-09T07:59:00+00:00"},{"id":"weekly-reset","label":"Weekly reset","resets_left":1,"ends_at":null}]"#.utf8)
        let grants = try JSONDecoder().decode([ClaudeLimitResetStatus.Grant].self, from: cached)
        let rows = ClaudeUsageProvider.limitResets(from: grants, modelNames: [], now: Self.resetNow)
        XCTAssertEqual(rows.map(\.title), ["Fable 초기화", "한도 초기화"])
        XCTAssertEqual(rows.first?.description, Self.fableResetDescription)
    }

    func testOverageIncludedModelUsesAccountScopedLabel() {
        let rows = ClaudeUsageProvider.limitResets(from: [
            Self.grant("launch-xyz", left: 1, label: "New model launch"),
        ], modelNames: ["Nova"], now: Self.resetNow)
        XCTAssertEqual(rows.first?.title, "Nova 초기화")
        XCTAssertEqual(
            rows.first?.description,
            "5시간 한도와 Nova 허용량을 다시 채우고, 주간 한도에서 차감된 Nova 사용분을 되돌려 드립니다. 주간 사용량 전체가 초기화되지는 않습니다."
        )
    }

    func testKoreanParticles() {
        XCTAssertEqual(KoreanParticle.object(after: "5시간 한도"), "를")
        XCTAssertEqual(KoreanParticle.object(after: "Fable 허용량"), "을")
        XCTAssertEqual(KoreanParticle.and(after: "주간 한도"), "와")
        XCTAssertEqual(KoreanParticle.and(after: "Opus 허용량"), "과")
    }
}

// MARK: - Mock URL Protocol

private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var stubData: Data = Data()
    nonisolated(unsafe) static var stubStatusCode: Int = 200
    nonisolated(unsafe) static var stubHeaders: [String: String]?
    nonisolated(unsafe) static var onRequest: ((URLRequest) -> Void)?
    nonisolated(unsafe) static var requestCount = 0

    static func reset() {
        stubData = Data()
        stubStatusCode = 200
        stubHeaders = nil
        onRequest = nil
        requestCount = 0
    }

    static func stubResponse(data: Data, statusCode: Int, headers: [String: String]? = nil) {
        stubData = data
        stubStatusCode = statusCode
        stubHeaders = headers
    }

    static func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        MockURLProtocol.requestCount += 1
        MockURLProtocol.onRequest?(request)

        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: MockURLProtocol.stubStatusCode,
            httpVersion: nil,
            headerFields: MockURLProtocol.stubHeaders
        )!

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: MockURLProtocol.stubData)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class TokenBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: String?

    init(_ value: String?) { current = value }

    var value: String? {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}

private final class SnapshotBox: @unchecked Sendable {
    private let lock = NSLock()
    private var current: ClaudeStatusLineSnapshot?

    init(_ value: ClaudeStatusLineSnapshot?) { current = value }

    var value: ClaudeStatusLineSnapshot? {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}

private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) { current = start }

    func now() -> Date {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by interval: TimeInterval) {
        lock.lock()
        current += interval
        lock.unlock()
    }
}

private final class CLICounterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue: Int = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedValue
    }

    func increment() {
        lock.lock()
        storedValue += 1
        lock.unlock()
    }
}

private final class ServiceCallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String] = []

    func append(_ value: String) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
