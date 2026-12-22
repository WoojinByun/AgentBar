import CryptoKit
import Foundation

// MARK: - API Response Models

struct ClaudeOAuthCredentials: Decodable, Sendable {
    let claudeAiOauth: ClaudeOAuthToken
}

struct ClaudeOAuthToken: Decodable, Sendable {
    let accessToken: String
}

struct ClaudeUsageResponse: Decodable, Sendable {
    private let windows: [String: ClaudeUsageWindow]
    /// Model-scoped weekly limits from the `limits` array, in response order.
    let scopedWeeklyLimits: [ClaudeScopedLimit]
    /// Limit resets (`cedar_ember`), present only when requested with `?cedar_ember=1`.
    let limitResets: ClaudeLimitResetStatus?

    init(
        windows: [String: ClaudeUsageWindow] = [:],
        scopedWeeklyLimits: [ClaudeScopedLimit] = [],
        limitResets: ClaudeLimitResetStatus? = nil
    ) {
        self.windows = windows
        self.scopedWeeklyLimits = scopedWeeklyLimits
        self.limitResets = limitResets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        var parsed: [String: ClaudeUsageWindow] = [:]

        for key in container.allKeys {
            if let window = try? container.decode(ClaudeUsageWindow.self, forKey: key) {
                parsed[key.stringValue] = window
            }
        }
        self.windows = parsed

        let limits = DynamicCodingKey(stringValue: "limits").flatMap {
            try? container.decodeIfPresent([LossyLimit].self, forKey: $0)
        } ?? []
        self.scopedWeeklyLimits = limits.compactMap { $0.value?.scopedWeeklyLimit }
        self.limitResets = DynamicCodingKey(stringValue: "cedar_ember").flatMap {
            try? container.decodeIfPresent(ClaudeLimitResetStatus.self, forKey: $0)
        }
    }

    func mergedWindow(for baseKey: String) -> ClaudeUsageWindow? {
        if let exact = windows[baseKey] {
            return exact
        }

        let prefix = "\(baseKey)_"
        let candidates = windows
            .filter { $0.key.hasPrefix(prefix) }
            .map(\.value)
        guard !candidates.isEmpty else { return nil }

        let utilization = candidates.map(\.utilization).max() ?? 0
        let resetTime = candidates
            .compactMap { window -> (Date, String)? in
                guard let resetRaw = window.resets_at,
                      let resetDate = DateUtils.parseISO8601(resetRaw) else {
                    return nil
                }
                return (resetDate, resetRaw)
            }
            .sorted { $0.0 < $1.0 }
            .first?
            .1

        return ClaudeUsageWindow(utilization: utilization, resets_at: resetTime)
    }
}

struct ClaudeUsageWindow: Decodable, Sendable {
    let utilization: Double
    let resets_at: String?
}

/// A weekly limit that applies to one model only. The usage API reports it in
/// `limits` as `{"kind": "weekly_scoped", "percent": 17, "resets_at": "...",
/// "scope": {"model": {"id": null, "display_name": "Fable"}}}`; the top-level
/// `seven_day_<model>` keys stay null for it.
struct ClaudeScopedLimit: Equatable, Sendable {
    /// The model's display name, used as the row label (e.g. "Fable").
    let label: String
    let utilization: Double
    let resetsAt: String?

    var window: ClaudeUsageWindow { ClaudeUsageWindow(utilization: utilization, resets_at: resetsAt) }
}

/// One entry of the usage API's `limits` array.
struct ClaudeUsageLimit: Decodable, Sendable {
    struct Scope: Decodable, Sendable {
        struct Model: Decodable, Sendable {
            let display_name: String?
        }
        let model: Model?
    }

    let kind: String?
    let percent: Double?
    let percent_precise: Double?
    let resets_at: String?
    let scope: Scope?

    var scopedWeeklyLimit: ClaudeScopedLimit? {
        guard kind == "weekly_scoped",
              let name = scope?.model?.display_name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !name.isEmpty,
              let utilization = percent ?? percent_precise else {
            return nil
        }
        return ClaudeScopedLimit(label: name, utilization: utilization, resetsAt: resets_at)
    }
}

/// The usage API's limit-reset block (`cedar_ember`), as Claude Code's `/limit-reset` reads it:
/// `{"eligible": true, "ineligible_reason": null, "grants": [{"id": "...", "label": "...",
/// "resets_total": 1, "resets_left": 1, "starts_at": "...", "ends_at": "...", "usable_now": true, ...}], ...}`.
/// A request whose client is not Claude Code gets `eligible: false, ineligible_reason: "surface"`
/// with no grants, which says nothing about what the account holds.
struct ClaudeLimitResetStatus: Decodable, Equatable, Sendable {
    /// One grant of resets. `clears` names the limits a reset refills: "five_hour",
    /// "seven_day", or a scoped weekly limit ("seven_day_overage_included" is the
    /// overage-included model's allowance, i.e. Fable; "seven_day_opus", "seven_day_sonnet").
    /// `unavailable_reason` is "unavailable" once used up, or "needs_limit", "cannot_clear",
    /// "blocked_five_hour", "blocked_seven_day", "blocked_opus", "blocked_sonnet",
    /// "blocked_other" while it can't be used. Each field decodes on its own so a new
    /// shape of one field never drops the grant.
    struct Grant: Codable, Equatable, Sendable {
        let id: String?
        let label: String?
        let resets_left: Int?
        let ends_at: String?
        let clears: [String]?
        let type: String?
        let gives_back_weekly: Bool?
        let use_requires_limit: Bool?
        let usable_now: Bool?
        let unavailable_reason: String?
        let paused: Bool?

        init(
            id: String?, label: String?, resets_left: Int?, ends_at: String?,
            clears: [String]? = nil, type: String? = nil, gives_back_weekly: Bool? = nil,
            use_requires_limit: Bool? = nil, usable_now: Bool? = nil,
            unavailable_reason: String? = nil, paused: Bool? = nil
        ) {
            self.id = id
            self.label = label
            self.resets_left = resets_left
            self.ends_at = ends_at
            self.clears = clears
            self.type = type
            self.gives_back_weekly = gives_back_weekly
            self.use_requires_limit = use_requires_limit
            self.usable_now = usable_now
            self.unavailable_reason = unavailable_reason
            self.paused = paused
        }

        private enum CodingKeys: String, CodingKey {
            case id, label, resets_left, ends_at, clears, type, gives_back_weekly
            case use_requires_limit, usable_now, unavailable_reason, paused
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try? c.decodeIfPresent(String.self, forKey: .id)
            label = try? c.decodeIfPresent(String.self, forKey: .label)
            resets_left = try? c.decodeIfPresent(Int.self, forKey: .resets_left)
            ends_at = try? c.decodeIfPresent(String.self, forKey: .ends_at)
            clears = try? c.decodeIfPresent([String].self, forKey: .clears)
            type = try? c.decodeIfPresent(String.self, forKey: .type)
            gives_back_weekly = try? c.decodeIfPresent(Bool.self, forKey: .gives_back_weekly)
            use_requires_limit = try? c.decodeIfPresent(Bool.self, forKey: .use_requires_limit)
            usable_now = try? c.decodeIfPresent(Bool.self, forKey: .usable_now)
            unavailable_reason = try? c.decodeIfPresent(String.self, forKey: .unavailable_reason)
            paused = try? c.decodeIfPresent(Bool.self, forKey: .paused)
        }
    }

    let eligible: Bool?
    let ineligible_reason: String?
    let grants: [Grant]

    init(eligible: Bool? = true, ineligible_reason: String? = nil, grants: [Grant]) {
        self.eligible = eligible
        self.ineligible_reason = ineligible_reason
        self.grants = grants
    }

    private enum CodingKeys: String, CodingKey {
        case eligible, ineligible_reason, grants
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        eligible = try? container.decodeIfPresent(Bool.self, forKey: .eligible)
        ineligible_reason = try? container.decodeIfPresent(String.self, forKey: .ineligible_reason)
        let lossy = (try? container.decodeIfPresent([LossyGrant].self, forKey: .grants)) ?? []
        grants = lossy.compactMap(\.value)
    }

    /// False when the server withheld the grants because of the requesting client.
    var describesAccount: Bool { ineligible_reason != "surface" }

    private struct LossyGrant: Decodable {
        let value: Grant?
        init(from decoder: Decoder) throws { value = try? Grant(from: decoder) }
    }
}

/// Decodes an array element without failing the whole array on one bad entry.
private struct LossyLimit: Decodable {
    let value: ClaudeUsageLimit?

    init(from decoder: Decoder) throws {
        value = try? ClaudeUsageLimit(from: decoder)
    }
}

/// What a grant's resets refill, which names its row. Only grants of the exact same kind
/// share a row: the Claude app lists a full reset and a Fable reset separately.
struct ClaudeLimitResetKind: Hashable, Sendable {
    /// Row family, in the order the Claude app lists them.
    enum Category: Int, Comparable, Sendable {
        /// Clears the account-wide weekly limit (`seven_day`): the app's "전체 초기화".
        case full
        /// Clears one model's weekly allowance ("Fable 초기화").
        case model
        /// Clears only the 5-hour limit.
        case fiveHour
        case other

        static func < (lhs: Category, rhs: Category) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let category: Category
    /// For `.model`, the model whose allowance the reset refills ("Fable"); for `.full`,
    /// the model-scoped weekly limit it refills along with the weekly limit, if any.
    let modelName: String?
    let clears: Set<String>
    let givesBackWeekly: Bool
    let requiresLimit: Bool

    /// Scoped weekly limits a grant can clear, with the model they belong to; nil means
    /// the account's scoped limit label (the overage-included model, Fable).
    private static let scopedClears: [String: String?] = [
        "seven_day_overage_included": nil,
        "seven_day_opus": "Opus",
        "seven_day_sonnet": "Sonnet",
    ]

    init(grant: ClaudeLimitResetStatus.Grant, modelNames: [String]) {
        let clears = Set(grant.clears ?? [])
        self.clears = clears
        givesBackWeekly = grant.gives_back_weekly ?? false
        requiresLimit = grant.use_requires_limit ?? false

        let mentioned = (modelNames + ["Fable", "Opus", "Sonnet"]).first { name in
            !name.isEmpty && [grant.id, grant.label].contains {
                $0?.range(of: name, options: .caseInsensitive) != nil
            }
        }
        let scopedModel = clears.sorted().compactMap { Self.scopedClears[$0] }.first
            .map { $0 ?? mentioned ?? modelNames.first ?? "Fable" }

        if clears.contains("seven_day") {
            // Live 2026-12-22 "One full limit reset (December 2026)" clears five_hour,
            // seven_day and every scoped weekly limit with gives_back_weekly false. Every
            // grant reports type "full", so only `clears` tells it from a Fable reset.
            category = .full
            modelName = scopedModel
        } else if let scopedModel {
            category = .model
            modelName = scopedModel
        } else if grant.clears == nil, let mentioned {
            // Cached before `clears` was kept: only the id/label can name the model.
            category = .model
            modelName = mentioned
        } else if clears == ["five_hour"] {
            category = .fiveHour
            modelName = nil
        } else {
            category = .other
            modelName = nil
        }
    }

    /// Row title as the Claude app's usage settings name it ("전체 초기화", "Fable 초기화").
    var title: String {
        switch category {
        case .full: return clears.contains("five_hour") ? "전체 초기화" : "주간 한도 초기화"
        case .model: return "\(modelName ?? "모델") 초기화"
        case .fiveHour: return "5시간 초기화"
        case .other: return "한도 초기화"
        }
    }

    var description: String {
        var text: String
        switch category {
        case .full:
            text = ClaudeUsageProvider.fullResetDescription(clears: clears, modelName: modelName)
        case .model where clears.isEmpty:
            // A grant cached without `clears` was the 5h + model reset of v0.8.
            text = ClaudeUsageProvider.limitResetDescription(
                clears: ["five_hour"], modelName: modelName, givesBackWeekly: true
            )
        default:
            text = ClaudeUsageProvider.limitResetDescription(
                clears: clears, modelName: modelName, givesBackWeekly: givesBackWeekly
            )
        }
        if requiresLimit { text += " 한도에 도달했을 때만 사용할 수 있습니다." }
        return text
    }
}

/// Picks 와/과 and 을/를 by whether the preceding word ends in a final consonant.
enum KoreanParticle {
    static func and(after word: String) -> String { hasFinalConsonant(word) ? "과" : "와" }
    static func object(after word: String) -> String { hasFinalConsonant(word) ? "을" : "를" }

    private static func hasFinalConsonant(_ word: String) -> Bool {
        guard let scalar = word.unicodeScalars.last else { return false }
        let value = scalar.value
        guard (0xAC00...0xD7A3).contains(value) else { return false }
        return (value - 0xAC00) % 28 != 0
    }
}

// MARK: - Accounts

/// One Claude Code login. An empty `configDir` is the default `~/.claude` login;
/// any other value is the `CLAUDE_CONFIG_DIR` that login was created with.
struct ClaudeAccount: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var label: String
    var configDir: String

    /// Fixed ID so the default login keeps its pre-multi-account usage cache keys.
    static let defaultLoginID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    static let defaultLogin = ClaudeAccount(id: defaultLoginID, label: "", configDir: "")

    init(id: UUID = UUID(), label: String = "", configDir: String = "") {
        self.id = id
        self.label = label
        self.configDir = configDir
    }

    /// Absolute config dir with `~` expanded, or nil for the default login.
    var resolvedConfigDir: String? {
        let trimmed = configDir.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL.path
    }

    /// Claude Code names the Keychain item `Claude Code-credentials-<sha256(dir)[:8]>`
    /// when `CLAUDE_CONFIG_DIR` is set. Both slash spellings are tried because
    /// the CLI hashes the directory string it was given.
    var keychainServiceCandidates: [String] {
        let base = "Claude Code-credentials"
        guard let dir = resolvedConfigDir else { return [base] }
        let spellings = [dir, dir + "/"]
        return spellings.map { "\(base)-\(Self.shortSHA256($0.precomposedStringWithCanonicalMapping))" }
    }

    /// Plain-file credentials Claude Code writes when Keychain is unavailable.
    var credentialsFileURL: URL? {
        resolvedConfigDir.map { URL(fileURLWithPath: $0).appendingPathComponent(".credentials.json") }
    }

    /// Account metadata file (`oauthAccount.emailAddress`) for this login.
    var accountMetadataURL: URL {
        if let dir = resolvedConfigDir {
            return URL(fileURLWithPath: dir).appendingPathComponent(".claude.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    /// Organization of this config dir's current login (`oauthAccount.organizationUuid`).
    /// Statusline snapshots are only trusted from sessions running under this org.
    func organizationUUID() -> String? {
        guard let data = try? Data(contentsOf: accountMetadataURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = object["oauthAccount"] as? [String: Any],
              let org = oauth["organizationUuid"] as? String,
              !org.isEmpty else {
            return nil
        }
        return org
    }

    /// Signed-in email from the account metadata file, if any.
    func signedInEmail() -> String? {
        guard let data = try? Data(contentsOf: accountMetadataURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = object["oauthAccount"] as? [String: Any],
              let email = oauth["emailAddress"] as? String,
              !email.isEmpty else {
            return nil
        }
        return email
    }

    /// Row label: explicit label, then signed-in email, then the directory name.
    func displayLabel() -> String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let email = signedInEmail() { return email }
        if let dir = resolvedConfigDir { return (dir as NSString).lastPathComponent }
        return "default"
    }

    private static func shortSHA256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
            .prefix(8)
            .description
    }
}

/// Persists the Claude account list; an empty or missing list means the default login only.
enum ClaudeAccountStore {
    static let defaultsKey = "claudeAccounts"

    static func load(defaults: UserDefaults = .standard) -> [ClaudeAccount] {
        guard let data = defaults.data(forKey: defaultsKey),
              let accounts = try? JSONDecoder().decode([ClaudeAccount].self, from: data),
              !accounts.isEmpty else {
            return [.defaultLogin]
        }
        return accounts
    }

    static func save(_ accounts: [ClaudeAccount], defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        defaults.set(data, forKey: defaultsKey)
    }
}

// MARK: - Provider

final class ClaudeUsageProvider: UsageProviderProtocol, @unchecked Sendable {
    let serviceType: ServiceType = .claude
    let account: ClaudeAccount
    /// Position among several configured accounts; nil when only one is configured.
    let accountIndex: Int?

    private let session: URLSession
    private let credentialProvider: @Sendable () -> String?
    private let defaults: UserDefaults
    private let now: @Sendable () -> Date
    private let statusLineSnapshot: (@Sendable (ClaudeAccount) -> ClaudeStatusLineSnapshot?)?
    private let accountOrganization: @Sendable (ClaudeAccount) -> String?
    /// Nil disables the scoped-limit API refresh on the statusline path.
    private let scopedRefreshInterval: TimeInterval?

    /// `cedar_ember=1` adds the limit-reset block; `skip_spend=1` drops the unused spend block.
    /// Both are what Claude Code itself sends, so the call count does not change.
    static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage?cedar_ember=1&skip_spend=1")!
    /// The server only reports limit-reset grants to Claude Code clients
    /// (others get `ineligible_reason: "surface"`), which it tells apart by User-Agent.
    static let usageUserAgent = "claude-cli/2.1.348 (external, cli)"

    private static let tokenCacheLock = NSLock()
    private static let defaultCacheTTL: TimeInterval = 60
    private static let securityCLITimeout: TimeInterval = 2
    /// 429 backoff: doubles per consecutive 429 up to the cap. The endpoint sends
    /// `retry-after: 0`, so without this every poll would hit the limit again.
    private static let rateLimitBaseBackoff: TimeInterval = 60
    private static let rateLimitMaxBackoff: TimeInterval = 15 * 60
    private static let retryAfterMax: TimeInterval = 60 * 60
    /// Statusline `rate_limits` at most this old replace the usage API call.
    static let statusLineMaxAge: TimeInterval = 60
    nonisolated(unsafe) private static var tokenCache: [String: (token: String?, lookedUpAt: Date)] = [:]
    typealias SecurityCLIProcessRuntime = CLIProcessRuntime
    nonisolated(unsafe) static var securityCLIRunner: @Sendable (_ service: String, _ timeout: TimeInterval) -> String? = {
        service, timeout in
        runSecurityCLICommand(service: service, timeout: timeout)
    }

    init(
        session: URLSession = .shared,
        credentialProvider: (@Sendable () -> String?)? = nil,
        defaults: UserDefaults = .standard,
        account: ClaudeAccount = .defaultLogin,
        accountIndex: Int? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        statusLineSnapshot: (@Sendable (ClaudeAccount) -> ClaudeStatusLineSnapshot?)? = nil,
        accountOrganization: (@Sendable (ClaudeAccount) -> String?)? = nil,
        scopedRefreshInterval: TimeInterval? = ClaudeUsageProvider.scopedLimitsRefreshInterval
    ) {
        self.session = session
        self.credentialProvider = credentialProvider ?? { Self.readToken(for: account) }
        self.defaults = defaults
        self.account = account
        self.accountIndex = accountIndex
        self.now = now
        self.statusLineSnapshot = statusLineSnapshot
        self.accountOrganization = accountOrganization ?? { $0.organizationUUID() }
        self.scopedRefreshInterval = scopedRefreshInterval
    }

    /// Shown only when several accounts are configured or the user named this one.
    var accountLabel: String? {
        let hasExplicitLabel = !account.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard accountIndex != nil || hasExplicitLabel else { return nil }
        return account.displayLabel()
    }

    /// Added accounts stay visible even before login so a missing login is explained.
    func isConfigured() async -> Bool {
        account.resolvedConfigDir != nil || credentialProvider() != nil
    }

    func fetchUsage() async throws -> UsageData {
        let usage = try await fetchLimits()
        // A login that is missing shows no limit rows, so no reset line either.
        guard usage.showsFiveHourUsage else { return usage }
        return usage.withLimitResets(cachedLimitResets(now: now()))
    }

    private func fetchLimits() async throws -> UsageData {
        // Claude Code's statusline reports rate limits from its own API responses,
        // so a recent one costs no request to the heavily rate-limited usage API.
        if let snapshot = statusLineSnapshot?(account),
           let usage = usageFromStatusLine(snapshot) {
            // The statusline has no model-scoped limits; refresh those from the API now and then.
            let scoped = await refreshScopedLimitsIfDue() ?? cachedScopedMetrics(now: now())
            return usage.withExtraUsage(scoped)
        }

        // Between turns the snapshot ages out within a minute; the values it left in the
        // cache are still current, so polling the API for them would only add requests.
        if let usage = recentStatusLineUsage() {
            let scoped = await refreshScopedLimitsIfDue() ?? cachedScopedMetrics(now: now())
            return usage.withExtraUsage(scoped)
        }

        guard let token = credentialProvider() else {
            if let dir = account.resolvedConfigDir {
                return (try? cachedOrThrow(APIError.unauthorized)) ?? notSignedInUsage(configDir: dir)
            }
            return try cachedOrThrow(APIError.unauthorized)
        }

        if isRateLimited() {
            return try cachedOrThrow(APIError.rateLimited)
        }
        if isRejectedToken(token) {
            return try cachedOrThrow(APIError.unauthorized)
        }

        let usageResponse: ClaudeUsageResponse
        do {
            usageResponse = try await requestUsage(token: token)
        } catch {
            return try cachedOrThrow(error)
        }
        defaults.set(now().timeIntervalSince1970, forKey: cacheKey("savedAt"))
        defaults.removeObject(forKey: cacheKey("savedFromStatusLine"))

        let fiveHour = resolveMetric(
            window: usageResponse.mergedWindow(for: "five_hour"),
            cacheKey: cacheKey("fiveHour")
        )
        let sevenDay = resolveMetric(
            window: usageResponse.mergedWindow(for: "seven_day"),
            cacheKey: cacheKey("sevenDay")
        )
        let scoped = resolveScopedMetrics(usageResponse.scopedWeeklyLimits)

        let planName = (defaults.string(forKey: "claudePlan")
            .flatMap { ClaudePlan(rawValue: $0) } ?? .pro).rawValue

        return UsageData(
            service: .claude,
            fiveHourUsage: fiveHour,
            weeklyUsage: sevenDay,
            lastUpdated: now(),
            isAvailable: true,
            planName: planName,
            accountLabel: accountLabel,
            accountIndex: accountIndex,
            extraUsage: scoped
        )
    }

    /// Persisted per account so a provider rebuild doesn't skip the backoff.
    private func isRateLimited() -> Bool {
        guard let until = defaults.object(forKey: cacheKey("rateLimitedUntil")) as? Double else { return false }
        return now().timeIntervalSince1970 < until
    }

    /// After a 401 the same token is not sent again for `rejectedTokenRetryDelay`;
    /// a token Claude Code has since refreshed is tried right away.
    static let rejectedTokenRetryDelay: TimeInterval = 15 * 60

    private func isRejectedToken(_ token: String) -> Bool {
        guard defaults.string(forKey: cacheKey("rejectedToken")) == Self.tokenFingerprint(token),
              let at = defaults.object(forKey: cacheKey("rejectedTokenAt")) as? Double else { return false }
        let elapsed = now().timeIntervalSince1970 - at
        return elapsed >= 0 && elapsed < Self.rejectedTokenRetryDelay
    }

    private func recordRejectedToken(_ token: String) {
        defaults.set(Self.tokenFingerprint(token), forKey: cacheKey("rejectedToken"))
        defaults.set(now().timeIntervalSince1970, forKey: cacheKey("rejectedTokenAt"))
        // Re-read the Keychain on the next poll instead of reusing the cached token.
        Self.invalidateTokenCache(services: account.keychainServiceCandidates)
    }

    private func clearRejectedToken() {
        defaults.removeObject(forKey: cacheKey("rejectedToken"))
        defaults.removeObject(forKey: cacheKey("rejectedTokenAt"))
    }

    /// Short hash so the rejected token itself is never stored.
    static func tokenFingerprint(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Calls the usage API once. Records 429 backoff and the scoped-limit fetch time;
    /// throws `APIError` for non-2xx answers. An undecodable 2xx body yields an empty response.
    private func requestUsage(token: String) async throws -> ClaudeUsageResponse {
        var request = URLRequest(url: Self.usageURL, timeoutInterval: 10)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue(Self.usageUserAgent, forHTTPHeaderField: "User-Agent")
        defaults.set(now().timeIntervalSince1970, forKey: cacheKey("scopedFetchedAt"))

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }
        if httpResponse.statusCode == 429 {
            recordRateLimit(retryAfter: httpResponse.value(forHTTPHeaderField: "Retry-After"))
            throw APIError.rateLimited
        }
        if httpResponse.statusCode == 401 {
            recordRejectedToken(token)
            throw APIError.unauthorized
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            throw APIError.httpError(httpResponse.statusCode)
        }
        clearRateLimit()
        clearRejectedToken()
        defaults.removeObject(forKey: cacheKey("scopedFailureStreak"))
        let usage = (try? JSONDecoder().decode(ClaudeUsageResponse.self, from: data)) ?? ClaudeUsageResponse()
        saveLimitResets(usage.limitResets)
        return usage
    }

    // MARK: - Limit resets ("Fable 초기화")

    /// Keeps the grants of a response that describes the account. A response without
    /// the block, or one withheld for the client surface, leaves the last known grants.
    private func saveLimitResets(_ status: ClaudeLimitResetStatus?) {
        guard let status, status.describesAccount,
              let data = try? JSONEncoder().encode(status.grants) else { return }
        defaults.set(data, forKey: cacheKey("limitResetGrants"))
    }

    /// The account's resets from the last response that reported them; nil when none
    /// ever did. Grants past their `ends_at` no longer count.
    private func cachedLimitResets(now: Date) -> [LimitResetCredit]? {
        guard let data = defaults.data(forKey: cacheKey("limitResetGrants")),
              let grants = try? JSONDecoder().decode([ClaudeLimitResetStatus.Grant].self, from: data) else {
            return nil
        }
        return Self.limitResets(from: grants, modelNames: storedScopedLabels(), now: now)
    }

    /// One row per kind of reset, titled and described from what its grants refill
    /// (`clears`) the way the Claude app's usage settings list them: "전체 초기화" (clears
    /// the weekly limit; Claude Code's "Weekly limits reset") first, then model resets
    /// ("Fable 초기화"), "5시간 초기화" and "한도 초기화". Grants of different kinds never
    /// share a row. Grants past `ends_at` drop out; a kind whose unexpired grants are all
    /// used up reads "… 없음", and an account with no unexpired grant at all gets a
    /// single "한도 초기화 없음".
    static func limitResets(
        from grants: [ClaudeLimitResetStatus.Grant],
        modelNames: [String],
        now: Date
    ) -> [LimitResetCredit] {
        let unexpired = grants.filter { grant in
            guard let endsAt = grant.ends_at.flatMap({ DateUtils.parseISO8601($0) }) else { return true }
            return endsAt > now
        }
        guard !unexpired.isEmpty else {
            return [LimitResetCredit(
                title: "한도 초기화", count: 0, expiresAt: nil,
                description: limitResetDescription(clears: [], modelName: nil, givesBackWeekly: false)
            )]
        }

        var order: [ClaudeLimitResetKind] = []
        var groups: [ClaudeLimitResetKind: [ClaudeLimitResetStatus.Grant]] = [:]
        for grant in unexpired {
            let kind = ClaudeLimitResetKind(grant: grant, modelNames: modelNames)
            if groups[kind] == nil { order.append(kind) }
            groups[kind, default: []].append(grant)
        }

        // Stable sort keeps the response order within a category.
        let sorted = order.enumerated().sorted {
            ($0.element.category, $0.offset) < ($1.element.category, $1.offset)
        }.map(\.element)
        var usedIDs: Set<String> = []
        return sorted.map { kind in
            let group = groups[kind] ?? []
            let left = group.filter { ($0.resets_left ?? 0) > 0 }
            // Two kinds can share a title (e.g. one needs a limit hit first); rows need unique ids.
            var id = kind.title
            var suffix = 2
            while !usedIDs.insert(id).inserted {
                id = "\(kind.title)#\(suffix)"
                suffix += 1
            }
            return LimitResetCredit(
                id: id,
                title: kind.title,
                count: left.reduce(0) { $0 + ($1.resets_left ?? 0) },
                expiresAt: left.compactMap { $0.ends_at.flatMap(DateUtils.parseISO8601) }.min(),
                description: kind.description,
                note: unusableNote(for: left)
            )
        }
    }

    /// Short reason none of the grants with resets left can be used right now, worded
    /// after Claude Code's `/limit-reset` messages; nil when one can be or nothing says.
    static func unusableNote(for grants: [ClaudeLimitResetStatus.Grant]) -> String? {
        guard !grants.isEmpty, !grants.contains(where: { $0.usable_now == true }) else { return nil }
        if grants.contains(where: { $0.paused == true }) { return "일시 중지됨" }
        guard grants.contains(where: { $0.usable_now == false }) else { return nil }
        switch grants.lazy.compactMap(\.unavailable_reason).first {
        case "needs_limit": return "한도 도달 시 사용 가능"
        case "cannot_clear": return "도달한 한도는 못 채움"
        case "blocked_five_hour": return "5시간 한도 도달로 사용 불가"
        case "blocked_seven_day": return "주간 한도 도달로 사용 불가"
        case "blocked_opus": return "Opus 주간 한도 도달로 사용 불가"
        case "blocked_sonnet": return "Sonnet 주간 한도 도달로 사용 불가"
        case "blocked_other": return "다른 한도 도달로 사용 불가"
        default: return "지금은 사용 불가"
        }
    }

    /// Tooltip text, worded as in the Claude app's usage settings: "5시간 한도와 Fable
    /// 허용량을 다시 채우고, 주간 한도에서 차감된 Fable 사용분을 되돌려 드립니다. 주간 사용량
    /// 전체가 초기화되지는 않습니다." Other kinds follow the same pattern from `clears`.
    static func limitResetDescription(clears: Set<String>, modelName: String?, givesBackWeekly: Bool) -> String {
        var parts: [String] = []
        if clears.contains("five_hour") { parts.append("5시간 한도") }
        if clears.contains("seven_day") { parts.append("주간 한도") }
        if let modelName { parts.append("\(modelName) 허용량") }
        let refills: String
        if parts.isEmpty {
            refills = "사용 한도"
        } else {
            refills = parts.dropFirst().reduce(parts[0]) { joined, part in
                joined + KoreanParticle.and(after: joined) + " " + part
            }
        }
        let object = refills + KoreanParticle.object(after: refills)
        var text: String
        if givesBackWeekly, let modelName, !clears.contains("seven_day") {
            text = "\(object) 다시 채우고, 주간 한도에서 차감된 \(modelName) 사용분을 되돌려 드립니다."
        } else {
            text = "\(object) 다시 채웁니다."
        }
        if !clears.contains("seven_day") {
            text += " 주간 사용량 전체가 초기화되지는 않습니다."
        }
        return text
    }

    /// Tooltip for a reset that clears the weekly limit. The Claude app's ⓘ text for
    /// "전체 초기화" could not be read (app not installed), so it is generated from
    /// `clears`: "5시간 한도와 주간 한도(Fable 포함)를 모두 다시 채웁니다."
    static func fullResetDescription(clears: Set<String>, modelName: String?) -> String {
        let weekly = modelName.map { "주간 한도(\($0) 포함)" } ?? "주간 한도"
        guard clears.contains("five_hour") else {
            return "\(weekly)\(KoreanParticle.object(after: "주간 한도")) 다시 채웁니다."
        }
        return "5시간 한도\(KoreanParticle.and(after: "5시간 한도")) \(weekly)\(KoreanParticle.object(after: "주간 한도")) 모두 다시 채웁니다."
    }

    // MARK: - Model-scoped weekly limits

    /// While the statusline supplies 5h/7d, the usage API is asked at most this often
    /// for the model-scoped weekly limits the statusline does not carry. Weekly limits
    /// move slowly, and the endpoint answers bursts with long 429s.
    static let scopedLimitsRefreshInterval: TimeInterval = 20 * 60
    /// First retry delay after a failed scoped-limit fetch; doubles per consecutive
    /// failure up to the refresh interval.
    static let scopedRetryDelay: TimeInterval = 60
    /// Scoped fetches of different accounts are kept at least this far apart so
    /// several accounts never hit the endpoint in the same poll.
    static let scopedAccountSpacing: TimeInterval = 90
    private static let sharedScopedRequestKey = "claudeUsageShared.lastScopedRequest"

    /// Fetches scoped limits when the last API attempt is older than the refresh interval
    /// (or the failure retry delay). Returns nil when no fetch was due or it failed;
    /// callers then use the cache.
    private func refreshScopedLimitsIfDue() async -> [NamedUsageMetric]? {
        guard let interval = scopedRefreshInterval else { return nil }
        let now = self.now()
        if let last = defaults.object(forKey: cacheKey("scopedFetchedAt")) as? Double {
            let streak = defaults.integer(forKey: cacheKey("scopedFailureStreak"))
            let delay = streak > 0
                ? min(Self.scopedRetryDelay * pow(2, Double(min(streak - 1, 10))), interval)
                : interval
            let elapsed = now.timeIntervalSince1970 - last
            if elapsed >= 0, elapsed < delay { return nil }
        }
        guard !isRateLimited(), !otherAccountFetchedScopedRecently(now: now),
              let token = credentialProvider(), !isRejectedToken(token) else { return nil }
        defaults.set(
            ["account": account.id.uuidString, "at": now.timeIntervalSince1970] as [String: Any],
            forKey: Self.sharedScopedRequestKey
        )
        guard let response = try? await requestUsage(token: token) else {
            let streakKey = cacheKey("scopedFailureStreak")
            defaults.set(defaults.integer(forKey: streakKey) + 1, forKey: streakKey)
            return nil
        }
        return resolveScopedMetrics(response.scopedWeeklyLimits)
    }

    private func otherAccountFetchedScopedRecently(now: Date) -> Bool {
        guard let last = defaults.dictionary(forKey: Self.sharedScopedRequestKey),
              let other = last["account"] as? String, other != account.id.uuidString,
              let at = last["at"] as? Double else { return false }
        let elapsed = now.timeIntervalSince1970 - at
        return elapsed >= 0 && elapsed < Self.scopedAccountSpacing
    }

    /// Resolves each reported scoped limit through the same cache rules as 5h/7d. A limit
    /// missing from this response keeps its row while its cached value is still valid.
    private func resolveScopedMetrics(_ limits: [ClaudeScopedLimit]) -> [NamedUsageMetric] {
        let now = self.now()
        var result: [NamedUsageMetric] = []
        var labels: [String] = []
        for limit in limits where !labels.contains(limit.label) {
            labels.append(limit.label)
            let metric = resolveMetric(window: limit.window, cacheKey: scopedCacheKey(limit.label))
            result.append(NamedUsageMetric(label: limit.label, metric: metric))
        }
        for label in storedScopedLabels() where !labels.contains(label) {
            guard let cached = validCachedMetric(forKey: scopedCacheKey(label), now: now) else { continue }
            labels.append(label)
            result.append(NamedUsageMetric(label: label, metric: cached))
        }
        defaults.set(labels, forKey: cacheKey("scopedLabels"))
        return result
    }

    /// Every limit the last successful response reported keeps its row. One whose cached
    /// reset has passed shows 0% without a reset time, as 5h/7d do in the same case:
    /// a new window has started and its usage is unknown until the API answers again.
    /// Only a successful response that no longer reports a limit removes its row.
    private func cachedScopedMetrics(now: Date) -> [NamedUsageMetric] {
        storedScopedLabels().map { label in
            let metric = validCachedMetric(forKey: scopedCacheKey(label), now: now)
                ?? UsageMetric(used: 0, total: 100, unit: .percent, resetTime: nil)
            return NamedUsageMetric(label: label, metric: metric)
        }
    }

    private func hasLiveScopedCache(now: Date) -> Bool {
        storedScopedLabels().contains { validCachedMetric(forKey: scopedCacheKey($0), now: now) != nil }
    }

    private func storedScopedLabels() -> [String] {
        defaults.stringArray(forKey: cacheKey("scopedLabels")) ?? []
    }

    /// "Fable" -> `claudeUsageCache.fable` (per-account prefix as for 5h/7d).
    private func scopedCacheKey(_ label: String) -> String {
        let slug = label.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        return cacheKey(slug)
    }

    // MARK: - Statusline snapshots

    /// Uses a snapshot only when
    /// 1. the session runs under this account's current login: its transcript's last
    ///    `credential_org` equals the config dir's `oauthAccount.organizationUuid`
    ///    (an unknown identity on either side rejects it), and
    /// 2. its data is fresh: the session's last API response (last assistant message,
    ///    capped by the snapshot time) is at most `statusLineMaxAge` old. Idle sessions
    ///    re-render their statusline with hours-old rate limits, so render time alone is not enough.
    /// Accepted values are authoritative: drops (including to 0) are taken as-is and
    /// written to the same cache the API path and stale notice read.
    private func usageFromStatusLine(_ snapshot: ClaudeStatusLineSnapshot) -> UsageData? {
        guard snapshot.fiveHour != nil || snapshot.sevenDay != nil,
              let sessionOrg = snapshot.sessionOrganizationUUID,
              let accountOrg = accountOrganization(account),
              sessionOrg == accountOrg,
              let lastAPIResponse = snapshot.lastAPIResponseAt else {
            return nil
        }
        let now = self.now()
        let observedAt = min(lastAPIResponse, snapshot.receivedAt)
        let age = now.timeIntervalSince(observedAt)
        guard age >= -Self.statusLineMaxAge, age <= Self.statusLineMaxAge else { return nil }

        // Claude Code omits a window the API did not report or whose reset passed.
        // If the cache still holds a live value for it, showing the snapshot would mix
        // two sources in one row set, so the API path decides instead.
        let fiveHourKey = cacheKey("fiveHour")
        let sevenDayKey = cacheKey("sevenDay")
        if snapshot.fiveHour == nil, validCachedMetric(forKey: fiveHourKey, now: now) != nil { return nil }
        if snapshot.sevenDay == nil, validCachedMetric(forKey: sevenDayKey, now: now) != nil { return nil }

        let fiveHour = applyStatusLineWindow(snapshot.fiveHour, cacheKey: fiveHourKey)
        let sevenDay = applyStatusLineWindow(snapshot.sevenDay, cacheKey: sevenDayKey)
        defaults.set(observedAt.timeIntervalSince1970, forKey: cacheKey("savedAt"))
        defaults.set(true, forKey: cacheKey("savedFromStatusLine"))

        let planName = (defaults.string(forKey: "claudePlan")
            .flatMap { ClaudePlan(rawValue: $0) } ?? .pro).rawValue

        return UsageData(
            service: .claude,
            fiveHourUsage: fiveHour,
            weeklyUsage: sevenDay,
            lastUpdated: observedAt,
            isAvailable: true,
            planName: planName,
            accountLabel: accountLabel,
            accountIndex: accountIndex
        )
    }

    /// Cached values younger than this that came from an accepted statusline snapshot
    /// are shown as current, without asking the usage API or showing a stale notice.
    static let statusLineCacheGrace: TimeInterval = 10 * 60

    /// The cache as left by a recent statusline snapshot, or nil when the last saved
    /// values came from the API or are older than `statusLineCacheGrace`.
    private func recentStatusLineUsage() -> UsageData? {
        guard defaults.bool(forKey: cacheKey("savedFromStatusLine")),
              let savedAt = defaults.object(forKey: cacheKey("savedAt")) as? Double else { return nil }
        let now = self.now()
        let age = now.timeIntervalSince1970 - savedAt
        guard age >= 0, age <= Self.statusLineCacheGrace else { return nil }
        let fiveHour = validCachedMetric(forKey: cacheKey("fiveHour"), now: now)
        let sevenDay = validCachedMetric(forKey: cacheKey("sevenDay"), now: now)
        // With neither window live there is nothing current to show; ask the API.
        guard fiveHour != nil || sevenDay != nil else { return nil }
        let zeroPercent = UsageMetric(used: 0, total: 100, unit: .percent, resetTime: nil)
        let planName = (defaults.string(forKey: "claudePlan")
            .flatMap { ClaudePlan(rawValue: $0) } ?? .pro).rawValue
        return UsageData(
            service: .claude,
            fiveHourUsage: fiveHour ?? zeroPercent,
            weeklyUsage: sevenDay ?? zeroPercent,
            lastUpdated: Date(timeIntervalSince1970: savedAt),
            isAvailable: true,
            planName: planName,
            accountLabel: accountLabel,
            accountIndex: accountIndex
        )
    }

    /// A missing window here has no live cached value: it is not active, so it shows 0%.
    private func applyStatusLineWindow(_ window: ClaudeStatusLineWindow?, cacheKey: String) -> UsageMetric {
        guard let window else {
            return UsageMetric(used: 0, total: 100, unit: .percent, resetTime: nil)
        }
        let metric = UsageMetric(used: window.usedPercentage, total: 100, unit: .percent, resetTime: window.resetsAt)
        defaults.removeObject(forKey: "\(cacheKey).pendingZero")
        saveMetricCache(metric, forKey: cacheKey)
        return metric
    }

    /// Returns cached usage data when available, otherwise re-throws the original error.
    /// This preserves valid 7d values when the API fails (e.g. token expiry overnight)
    /// but the 7d reset window hasn't passed yet. The result stays available so the
    /// menu bar keeps it, but carries the last success time and a stale notice.
    private func cachedOrThrow(_ error: Error) throws -> UsageData {
        let now = self.now()
        let fiveHour = validCachedMetric(forKey: cacheKey("fiveHour"), now: now)
        let sevenDay = validCachedMetric(forKey: cacheKey("sevenDay"), now: now)
        guard fiveHour != nil || sevenDay != nil || hasLiveScopedCache(now: now) else { throw error }
        let scoped = cachedScopedMetrics(now: now)

        let zeroPercent = UsageMetric(used: 0, total: 100, unit: .percent, resetTime: nil)
        let planName = (defaults.string(forKey: "claudePlan")
            .flatMap { ClaudePlan(rawValue: $0) } ?? .pro).rawValue

        let savedAt = (defaults.object(forKey: cacheKey("savedAt")) as? Double)
            .map { Date(timeIntervalSince1970: $0) }
        let isRateLimited: Bool
        if case APIError.rateLimited = error { isRateLimited = true } else { isRateLimited = false }

        return UsageData(
            service: .claude,
            fiveHourUsage: fiveHour ?? zeroPercent,
            weeklyUsage: sevenDay ?? zeroPercent,
            lastUpdated: savedAt ?? now,
            isAvailable: true,
            planName: planName,
            statusMessage: isRateLimited
                ? "Rate limited — showing last known usage"
                : "Update failed — showing last known usage",
            accountLabel: accountLabel,
            accountIndex: accountIndex,
            extraUsage: scoped
        )
    }

    /// Honors a positive `Retry-After` (seconds); otherwise backs off exponentially.
    private func recordRateLimit(retryAfter: String?) {
        let streakKey = cacheKey("rateLimitStreak")
        let streak = defaults.integer(forKey: streakKey) + 1
        defaults.set(streak, forKey: streakKey)

        let delay: TimeInterval
        if let seconds = retryAfter.flatMap({ TimeInterval($0.trimmingCharacters(in: .whitespaces)) }),
           seconds > 0 {
            delay = min(seconds, Self.retryAfterMax)
        } else {
            let exponent = Double(min(streak - 1, 10))
            delay = min(Self.rateLimitBaseBackoff * pow(2, exponent), Self.rateLimitMaxBackoff)
        }
        defaults.set(now().addingTimeInterval(delay).timeIntervalSince1970, forKey: cacheKey("rateLimitedUntil"))
    }

    private func clearRateLimit() {
        defaults.removeObject(forKey: cacheKey("rateLimitStreak"))
        defaults.removeObject(forKey: cacheKey("rateLimitedUntil"))
    }

    /// The default login keeps the original keys so existing caches survive.
    private func cacheKey(_ window: String) -> String {
        account.id == ClaudeAccount.defaultLoginID
            ? "claudeUsageCache.\(window)"
            : "claudeUsageCache.\(account.id.uuidString).\(window)"
    }

    private func notSignedInUsage(configDir: String) -> UsageData {
        let zeroPercent = UsageMetric(used: 0, total: 100, unit: .percent, resetTime: nil)
        let shortDir = (configDir as NSString).abbreviatingWithTildeInPath
        return UsageData(
            service: .claude,
            fiveHourUsage: zeroPercent,
            weeklyUsage: nil,
            lastUpdated: now(),
            isAvailable: true,
            showsFiveHourUsage: false,
            statusMessage: "Not signed in. Run: CLAUDE_CONFIG_DIR=\(shortDir) claude",
            accountLabel: accountLabel,
            accountIndex: accountIndex
        )
    }

    private func resolveMetric(window: ClaudeUsageWindow?, cacheKey: String) -> UsageMetric {
        let now = self.now()
        let cached = validCachedMetric(forKey: cacheKey, now: now)

        guard let window else {
            return cached ?? UsageMetric(used: 0, total: 100, unit: .percent, resetTime: nil)
        }

        let incoming = UsageMetric(
            used: window.utilization,
            total: 100,
            unit: .percent,
            resetTime: window.resets_at.flatMap { DateUtils.parseISO8601($0) }
        )

        let pendingZeroKey = "\(cacheKey).pendingZero"
        if let cached, shouldPreferCachedMetric(cached, over: incoming, now: now) {
            // A usage reset pass drops to 0 without moving the boundary, so a zero
            // seen on two consecutive polls is accepted; a single one is a gap.
            guard incoming.resetTime != nil else { return cached }
            guard defaults.bool(forKey: pendingZeroKey) else {
                defaults.set(true, forKey: pendingZeroKey)
                return cached
            }
        }

        defaults.removeObject(forKey: pendingZeroKey)
        saveMetricCache(incoming, forKey: cacheKey)
        return incoming
    }

    private func validCachedMetric(forKey key: String, now: Date) -> UsageMetric? {
        guard let cached = loadMetricCache(forKey: key) else { return nil }

        if let reset = cached.resetTime, reset <= now {
            clearMetricCache(forKey: key)
            return nil
        }

        // Legacy or meaningless cache entry from older builds.
        if cached.used <= 0, cached.resetTime == nil {
            clearMetricCache(forKey: key)
            return nil
        }

        return cached
    }

    private func shouldPreferCachedMetric(
        _ cached: UsageMetric?,
        over incoming: UsageMetric,
        now: Date
    ) -> Bool {
        guard let cached else { return false }
        guard cached.used > 0 else { return false }
        guard let cachedReset = cached.resetTime, cachedReset > now else { return false }
        guard incoming.used <= 0 else { return false }

        // Idle sessions can return empty windows; keep cached usage until known reset.
        if incoming.resetTime == nil {
            return true
        }

        // If reset boundary didn't actually advance, sudden zero is likely a transient API gap.
        if let incomingReset = incoming.resetTime,
           abs(incomingReset.timeIntervalSince(cachedReset)) < 1 {
            return true
        }

        return false
    }

    private func saveMetricCache(_ metric: UsageMetric, forKey key: String) {
        defaults.set(metric.used, forKey: "\(key).used")
        defaults.set(metric.total, forKey: "\(key).total")
        defaults.set(metric.resetTime?.timeIntervalSince1970, forKey: "\(key).resetTime")
    }

    private func loadMetricCache(forKey key: String) -> UsageMetric? {
        guard defaults.object(forKey: "\(key).used") != nil else { return nil }
        let used = defaults.double(forKey: "\(key).used")
        let total = defaults.object(forKey: "\(key).total") != nil ? defaults.double(forKey: "\(key).total") : 100
        let resetTimestamp = defaults.object(forKey: "\(key).resetTime") as? Double
        let resetTime = resetTimestamp.map { Date(timeIntervalSince1970: $0) }
        return UsageMetric(used: used, total: total, unit: .percent, resetTime: resetTime)
    }

    private func clearMetricCache(forKey key: String) {
        defaults.removeObject(forKey: "\(key).used")
        defaults.removeObject(forKey: "\(key).total")
        defaults.removeObject(forKey: "\(key).resetTime")
        defaults.removeObject(forKey: "\(key).pendingZero")
    }

    // MARK: - Keychain Access via security CLI

    /// Reads the OAuth token for `account` from Keychain, falling back to the
    /// plain `.credentials.json` file in a custom config dir.
    static func readToken(for account: ClaudeAccount, now: Date = Date()) -> String? {
        if let token = readKeychainTokenViaCLI(services: account.keychainServiceCandidates, now: now) {
            return token
        }
        guard let fileURL = account.credentialsFileURL,
              let raw = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return nil
        }
        return parseAccessToken(from: raw)
    }

    /// Reads the Claude Code OAuth token using the `security` CLI to avoid
    /// per-app Keychain ACL prompts. The first service that yields a token wins.
    /// The result is cached per service list with a TTL matching the refresh interval.
    static func readKeychainTokenViaCLI(
        services: [String] = ClaudeAccount.defaultLogin.keychainServiceCandidates,
        now: Date = Date(),
        cacheTTL: TimeInterval? = nil
    ) -> String? {
        let effectiveTTL = max(0, cacheTTL ?? cacheTTLFromRefreshInterval())
        let cacheKey = services.joined(separator: "\n")
        tokenCacheLock.lock()
        defer { tokenCacheLock.unlock() }

        if let entry = tokenCache[cacheKey],
           now.timeIntervalSince(entry.lookedUpAt) < effectiveTTL {
            return entry.token
        }

        var token: String?
        for service in services {
            if let raw = securityCLIRunner(service, securityCLITimeout),
               let parsed = parseAccessToken(from: raw) {
                token = parsed
                break
            }
        }
        tokenCache[cacheKey] = (token, now)
        return token
    }

    static func invalidateTokenCache(services: [String]) {
        tokenCacheLock.lock()
        tokenCache.removeValue(forKey: services.joined(separator: "\n"))
        tokenCacheLock.unlock()
    }

    static func resetTokenCache() {
        tokenCacheLock.lock()
        tokenCache.removeAll()
        tokenCacheLock.unlock()
    }

    /// Parses the OAuth access token from the raw JSON credential blob.
    static func parseAccessToken(from jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let creds = try? JSONDecoder().decode(ClaudeOAuthCredentials.self, from: data) else {
            return nil
        }
        return creds.claudeAiOauth.accessToken
    }

    private static func cacheTTLFromRefreshInterval() -> TimeInterval {
        let refreshInterval = UserDefaults.standard.double(forKey: "refreshInterval")
        return refreshInterval > 0 ? refreshInterval : defaultCacheTTL
    }

    /// Runs `security find-generic-password -s <service> -w`
    /// which outputs the password data to stdout. The `security` binary is a
    /// system-trusted application so it bypasses per-app ACL prompts.
    private static func runSecurityCLICommand(service: String, timeout: TimeInterval) -> String? {
        CLIProcessExecutor.executeCommand(
            executableURL: URL(fileURLWithPath: "/usr/bin/security"),
            arguments: ["find-generic-password", "-s", service, "-w"],
            timeout: timeout
        )
    }

    static func executeSecurityCLICommand(timeout: TimeInterval, runtime: SecurityCLIProcessRuntime) -> String? {
        CLIProcessExecutor.executeCommand(timeout: timeout, runtime: runtime)
    }
}
