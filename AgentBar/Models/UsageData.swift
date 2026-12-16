import Foundation

struct UsageData: Identifiable, Sendable {
    let id = UUID()
    let service: ServiceType
    let fiveHourUsage: UsageMetric
    let weeklyUsage: UsageMetric?
    let lastUpdated: Date
    let isAvailable: Bool
    let planName: String?
    let showsFiveHourUsage: Bool
    let primaryLabel: String?
    let secondaryLabel: String?
    let resetCredits: UsageResetCredits?
    let statusMessage: String?
    /// Account name shown when a service has several accounts (e.g. two Claude logins).
    let accountLabel: String?
    /// Position among the service's accounts; nil when the service has one account.
    let accountIndex: Int?
    /// Extra limit rows shown under the 5h/7d rows, e.g. Claude's per-model weekly limit ("Fable").
    let extraUsage: [NamedUsageMetric]
    /// Claude limit reset held by the account ("Fable 초기화"). Nil when unknown
    /// (never fetched); a value with `count == 0` means the API confirmed none.
    let limitReset: LimitResetCredit?

    init(
        service: ServiceType,
        fiveHourUsage: UsageMetric,
        weeklyUsage: UsageMetric?,
        lastUpdated: Date,
        isAvailable: Bool,
        planName: String? = nil,
        showsFiveHourUsage: Bool = true,
        primaryLabel: String? = nil,
        secondaryLabel: String? = nil,
        resetCredits: UsageResetCredits? = nil,
        statusMessage: String? = nil,
        accountLabel: String? = nil,
        accountIndex: Int? = nil,
        extraUsage: [NamedUsageMetric] = [],
        limitReset: LimitResetCredit? = nil
    ) {
        self.service = service
        self.fiveHourUsage = fiveHourUsage
        self.weeklyUsage = weeklyUsage
        self.lastUpdated = lastUpdated
        self.isAvailable = isAvailable
        self.planName = planName
        self.showsFiveHourUsage = showsFiveHourUsage
        self.primaryLabel = primaryLabel
        self.secondaryLabel = secondaryLabel
        self.resetCredits = resetCredits
        self.statusMessage = statusMessage
        self.accountLabel = accountLabel
        self.accountIndex = accountIndex
        self.extraUsage = extraUsage
        self.limitReset = limitReset
    }

    /// Copy with `extraUsage` replaced.
    func withExtraUsage(_ extraUsage: [NamedUsageMetric]) -> UsageData {
        copy(extraUsage: extraUsage, limitReset: limitReset)
    }

    /// Copy with `limitReset` replaced.
    func withLimitReset(_ limitReset: LimitResetCredit?) -> UsageData {
        copy(extraUsage: extraUsage, limitReset: limitReset)
    }

    private func copy(extraUsage: [NamedUsageMetric], limitReset: LimitResetCredit?) -> UsageData {
        UsageData(
            service: service,
            fiveHourUsage: fiveHourUsage,
            weeklyUsage: weeklyUsage,
            lastUpdated: lastUpdated,
            isAvailable: isAvailable,
            planName: planName,
            showsFiveHourUsage: showsFiveHourUsage,
            primaryLabel: primaryLabel,
            secondaryLabel: secondaryLabel,
            resetCredits: resetCredits,
            statusMessage: statusMessage,
            accountLabel: accountLabel,
            accountIndex: accountIndex,
            extraUsage: extraUsage,
            limitReset: limitReset
        )
    }

    /// Menu bar tag, numbered from the second account on (CC, CC2, ...).
    var shortName: String {
        guard let accountIndex, accountIndex > 0 else { return service.shortName }
        return "\(service.shortName)\(accountIndex + 1)"
    }

    /// Orders rows of the same service by account position.
    var accountSortIndex: Int { accountIndex ?? 0 }
}

/// A usage metric with its own row label.
struct NamedUsageMetric: Identifiable, Sendable {
    let label: String
    let metric: UsageMetric

    var id: String { label }
}

/// A limit reset the account can use, e.g. Claude's "Fable 초기화".
struct LimitResetCredit: Equatable, Sendable {
    /// Row title without the count, e.g. "Fable 초기화".
    let title: String
    /// Resets left across all grants; 0 means the account confirmed has none.
    let count: Int
    /// Earliest expiry among the grants that still have resets left.
    let expiresAt: Date?
    /// What using the reset does; shown as the row's tooltip.
    let description: String

    var isAvailable: Bool { count > 0 }
}

struct UsageResetCredits: Decodable, Sendable {
    let availableCount: Int
    let credits: [UsageResetCredit]?
}

struct UsageResetCredit: Decodable, Identifiable, Sendable {
    let id: String
    let status: String
    let expiresAt: Double?
    let title: String?
}

struct UsageMetric: Sendable {
    let used: Double
    let total: Double
    let unit: UsageUnit
    let resetTime: Date?

    var percentage: Double {
        guard total > 0 else { return 0 }
        return min(used / total, 1.0)
    }

    static let zero = UsageMetric(used: 0, total: 0, unit: .tokens, resetTime: nil)
}

enum UsageUnit: String, Sendable {
    case tokens = "tokens"
    case requests = "requests"
    case dollars = "USD"
    case percent = "%"
}
