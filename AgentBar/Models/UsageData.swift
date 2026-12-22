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
    /// Claude limit resets held by the account, one per kind ("Fable 초기화"). Nil when
    /// unknown (never fetched); a row with `count == 0` means the API confirmed none.
    let limitResets: [LimitResetCredit]?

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
        limitResets: [LimitResetCredit]? = nil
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
        self.limitResets = limitResets
    }

    /// Copy with `extraUsage` replaced.
    func withExtraUsage(_ extraUsage: [NamedUsageMetric]) -> UsageData {
        copy(extraUsage: extraUsage, limitResets: limitResets)
    }

    /// Copy with `limitResets` replaced.
    func withLimitResets(_ limitResets: [LimitResetCredit]?) -> UsageData {
        copy(extraUsage: extraUsage, limitResets: limitResets)
    }

    private func copy(extraUsage: [NamedUsageMetric], limitResets: [LimitResetCredit]?) -> UsageData {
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
            limitResets: limitResets
        )
    }

    /// Menu bar tag, numbered from the second account on (CC, CC2, ...).
    var shortName: String {
        guard let accountIndex, accountIndex > 0 else { return service.shortName }
        return "\(service.shortName)\(accountIndex + 1)"
    }

    /// Orders rows of the same service by account position.
    var accountSortIndex: Int { accountIndex ?? 0 }

    /// Reset rows shown in the popover: Claude's limit resets and Codex's reset credits
    /// share one row style (title ×N, earliest expiry, tooltip).
    func limitResetRows(now: Date = Date()) -> [LimitResetCredit] {
        (limitResets ?? []) + (resetCredits.map { LimitResetCredit.codexRows(from: $0, now: now) } ?? [])
    }
}

/// A usage metric with its own row label.
struct NamedUsageMetric: Identifiable, Sendable {
    let label: String
    let metric: UsageMetric

    var id: String { label }
}

/// A kind of limit reset the account can use, e.g. Claude's "Fable 초기화" or a Codex reset credit.
struct LimitResetCredit: Equatable, Identifiable, Sendable {
    /// Row title without the count, e.g. "Fable 초기화".
    let title: String
    /// Resets left of this kind; 0 means the account is confirmed to have none.
    let count: Int
    /// Earliest expiry among the resets that are still left.
    let expiresAt: Date?
    /// What using the reset does; shown as the row's tooltip.
    let description: String
    /// Short reason the reset can't be used right now ("일시 중지됨"), when known.
    let note: String?

    /// Row identity; the title unless two rows share one.
    let id: String

    init(id: String? = nil, title: String, count: Int, expiresAt: Date?, description: String, note: String? = nil) {
        self.id = id ?? title
        self.title = title
        self.count = count
        self.expiresAt = expiresAt
        self.description = description
        self.note = note
    }

    var isAvailable: Bool { count > 0 }

    /// Tooltip: what the reset does, then why it can't be used now (if known).
    var helpText: String {
        guard isAvailable, let note, !note.isEmpty else { return description }
        return "\(description)\n현재 상태: \(note)"
    }

    static let codexTitle = "전체 초기화"
    static let codexDescription = "Codex 사용 한도를 다시 채웁니다. AgentBar는 초기화권을 읽기만 하고 사용하지 않습니다."

    /// Codex reset credits as rows: available, unexpired credits grouped by title. When the
    /// server gives only a count, one row carries it without an expiry.
    static func codexRows(from credits: UsageResetCredits, now: Date) -> [LimitResetCredit] {
        let usable = (credits.credits ?? []).filter { credit in
            guard credit.status == "available" else { return false }
            guard let expiresAt = credit.expiresAt else { return true }
            return Date(timeIntervalSince1970: expiresAt) > now
        }
        guard !usable.isEmpty else {
            return [LimitResetCredit(
                title: codexTitle, count: max(credits.availableCount, 0), expiresAt: nil,
                description: codexDescription
            )]
        }
        var order: [String] = []
        var groups: [String: [UsageResetCredit]] = [:]
        for credit in usable {
            let title = credit.title.flatMap { $0.isEmpty ? nil : $0 } ?? codexTitle
            if groups[title] == nil { order.append(title) }
            groups[title, default: []].append(credit)
        }
        return order.map { title in
            let group = groups[title] ?? []
            return LimitResetCredit(
                title: title,
                count: group.count,
                expiresAt: group.compactMap(\.expiresAt).min().map { Date(timeIntervalSince1970: $0) },
                description: codexDescription
            )
        }
    }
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
