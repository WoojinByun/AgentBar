import SwiftUI

struct DetailPopoverView: View {
    @ObservedObject var viewModel: UsageViewModel
    @ObservedObject var updater: UpdaterService = .shared
    static let popoverWidth: CGFloat = 350
    /// Caps the service list so many accounts scroll instead of growing the popover off screen.
    static let maxServiceListHeight: CGFloat = 350
    @State private var serviceListHeight: CGFloat = 0
    private var displayUsageData: [UsageData] {
        Self.sortedForDisplay(viewModel.usageData)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Text("AgentBar")
                    .font(.headline)
                Spacer()
                if updater.isUpdatePending {
                    Button(action: installUpdate) {
                        Label("Update Available", systemImage: "arrow.down.circle.fill")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
                    .help("A new version of AgentBar is available")
                }
                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
            }

            Divider()

            if viewModel.usageData.isEmpty {
                Text("No usage data available")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(displayUsageData) { data in
                            ServiceDetailRow(data: data)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(key: ServiceListHeightKey.self, value: geo.size.height)
                        }
                    )
                }
                .frame(maxWidth: .infinity)
                .frame(height: min(serviceListHeight, Self.maxServiceListHeight))
                .onPreferenceChange(ServiceListHeightKey.self) { height in
                    serviceListHeight = height
                }
            }

            // Footer
            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if let error = viewModel.lastError {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    } else {
                        Text("Last updated: \(relativeTimeString())")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Text(Self.versionString)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .fixedSize()
                        updateFooterButton
                    }
                }
                .layoutPriority(0)
                Spacer(minLength: 8)
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .fixedSize()
            }
        }
        .padding()
        .frame(width: Self.popoverWidth)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// One compact capsule button right after the version: "Check for Updates" / "Update to X" /
    /// "Install & Relaunch", with an SF Symbol. Accent-tinted when an update is pending.
    /// Disabled while Sparkle is busy and in builds without an update feed (Debug).
    private var updateFooterButton: some View {
        let availability = updater.availability
        return Button(action: installUpdate) {
            Label(availability.footerButtonTitle, systemImage: availability.footerButtonSymbolName)
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
        }
        .buttonStyle(FooterUpdateButtonStyle(isPending: availability.isPending))
        .disabled(!Self.isUpdateButtonEnabled(hasFeed: updater.hasFeed, canCheckForUpdates: updater.canCheckForUpdates))
        .help(updater.hasFeed ? availability.footerButtonHelp : "Development build: no update feed")
        .fixedSize()
        .layoutPriority(1)
    }

    static func isUpdateButtonEnabled(hasFeed: Bool, canCheckForUpdates: Bool) -> Bool {
        hasFeed && canCheckForUpdates
    }

    private func installUpdate() {
        PopoverController.shared.hide()
        updater.checkForUpdates()
    }

    private func openSettings() {
        PopoverController.shared.hide()
        SettingsWindowController.shared.show()
    }

    static func sortedForDisplay(_ usageData: [UsageData]) -> [UsageData] {
        let serviceOrder: [ServiceType] = [.claude, .codex, .gemini, .copilot, .cursor, .opencode, .zai]
        return usageData.sorted { lhs, rhs in
            let lhsScore = max(lhs.fiveHourUsage.percentage, lhs.weeklyUsage?.percentage ?? 0)
            let rhsScore = max(rhs.fiveHourUsage.percentage, rhs.weeklyUsage?.percentage ?? 0)
            if lhsScore != rhsScore {
                return lhsScore > rhsScore
            }

            let lhsRank = serviceOrder.firstIndex(of: lhs.service) ?? serviceOrder.count
            let rhsRank = serviceOrder.firstIndex(of: rhs.service) ?? serviceOrder.count
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.accountSortIndex < rhs.accountSortIndex
        }
    }

    #if DEBUG
    func isBMCButtonVisibleForTesting() -> Bool {
        false
    }
    #endif

    /// App version for the footer: `v<CFBundleShortVersionString>`, with the build number
    /// in parentheses when it adds information (differs from the version and is not the default "1").
    static func resolvedVersionString(from info: [String: Any]?) -> String {
        guard let shortVersion = normalizedString(info?["CFBundleShortVersionString"] as? String) else {
            return "unknown"
        }
        let version = shortVersion.hasPrefix("v") ? shortVersion : "v\(shortVersion)"
        if let build = normalizedString(info?["CFBundleVersion"] as? String),
           build != shortVersion, build != "1" {
            return "\(version) (\(build))"
        }
        return version
    }

    private static func normalizedString(_ rawValue: String?) -> String? {
        guard let value = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static let versionString = resolvedVersionString(from: Bundle.main.infoDictionary)

    private func relativeTimeString() -> String {
        guard let latest = viewModel.usageData.map(\.lastUpdated).max() else {
            return "never"
        }
        let interval = Date().timeIntervalSince(latest)
        if interval < 5 { return "just now" }
        if interval < 60 { return "\(Int(interval))s ago" }
        return "\(Int(interval / 60))m ago"
    }
}

/// Reports the natural height of the service list inside the scroll view.
private struct ServiceListHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ServiceDetailRow: View {
    let data: UsageData

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle()
                    .fill(data.service.darkColor)
                    .frame(width: 8, height: 8)
                Text(data.service.rawValue)
                    .font(.subheadline.weight(.medium))
                if let accountLabel = data.accountLabel {
                    Text(accountLabel)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let planName = data.planName {
                    Text(planName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                MiniBarView(data: data)
                    .frame(width: 60, height: 8)
            }

            if data.showsFiveHourUsage {
                MetricRow(
                    label: data.primaryLabel ?? data.service.fiveHourLabel,
                    metric: data.fiveHourUsage,
                    showsExactResetTime: MetricRow.showsExactResetTime(
                        for: data.primaryLabel ?? data.service.fiveHourLabel
                    )
                )
            }
            if let weekly = data.weeklyUsage {
                let label = data.secondaryLabel ?? data.service.weeklyLabel
                MetricRow(
                    label: label,
                    metric: weekly,
                    showsExactResetTime: MetricRow.showsExactResetTime(for: label)
                )
            }
            // Model-scoped weekly limits (e.g. Claude "Fable") share the 7d row layout.
            ForEach(data.extraUsage) { extra in
                MetricRow(label: extra.label, metric: extra.metric, showsExactResetTime: true)
            }
            // Claude limit resets and Codex reset credits share one row style.
            ForEach(data.limitResetRows()) { reset in
                LimitResetRow(reset: reset)
            }
            if let message = data.statusMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                if data.showsFiveHourUsage || data.weeklyUsage != nil {
                    Text("Last success: \(MetricRow.resetTimestampText(for: data.lastUpdated))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// One kind of limit reset ("Fable 초기화 ×1 · ~03/09(화) 16:59"); muted "… 없음" when the
/// account has none. Hovering shows what the reset does and why it can't be used now.
struct LimitResetRow: View {
    let reset: LimitResetCredit

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.counterclockwise.circle")
                .font(.system(size: 9))
            Text(Self.titleText(for: reset))
                .lineLimit(1)
            Spacer(minLength: 4)
            if let expiry = Self.expiryText(for: reset) {
                Text(expiry)
            }
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(reset.isAvailable ? .secondary : .tertiary)
        .contentShape(Rectangle())
        .help(reset.helpText)
    }

    /// "Fable 초기화 ×1", with a short reason when it can't be used now ("· 일시 중지됨").
    static func titleText(for reset: LimitResetCredit) -> String {
        guard reset.isAvailable else { return "\(reset.title) 없음" }
        let title = "\(reset.title) ×\(reset.count)"
        guard let note = reset.note, !note.isEmpty else { return title }
        return "\(title) · \(note)"
    }

    static func expiryText(for reset: LimitResetCredit, timeZone: TimeZone = .current) -> String? {
        guard reset.isAvailable, let expiresAt = reset.expiresAt else { return nil }
        return "~" + MetricRow.resetTimestampText(for: expiresAt, timeZone: timeZone)
    }
}

struct MetricRow: View {
    let label: String
    let metric: UsageMetric
    let showsExactResetTime: Bool

    init(label: String, metric: UsageMetric, showsExactResetTime: Bool = false) {
        self.label = label
        self.metric = metric
        self.showsExactResetTime = showsExactResetTime
    }

    var body: some View {
        HStack {
            // Short labels (5h, 7d) keep a fixed column; longer ones like "Fable" widen it.
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 30, alignment: .leading)
            if metric.unit == .percent {
                Text(formatValue(metric.used, unit: metric.unit))
                    .font(.caption.monospacedDigit())
            } else {
                Text(formatValue(metric.used, unit: metric.unit))
                    .font(.caption.monospacedDigit())
                Text("/")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(formatValue(metric.total, unit: metric.unit))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let reset = metric.resetTime {
                let remaining = reset.timeIntervalSinceNow
                if remaining > 0 {
                    if showsExactResetTime {
                        Text(Self.resetTimestampText(for: reset))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text(formatDuration(remaining))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 8))
                        .foregroundStyle(.secondary)
                }
            }
            Text("\(Int(metric.percentage * 100))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(metric.percentage > 0.8 ? .red : .primary)
                .frame(width: 30, alignment: .trailing)
        }
    }

    static func resetTimestampText(for resetTime: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM/dd(EEE) HH:mm"
        return formatter.string(from: resetTime)
    }

    static func showsExactResetTime(for label: String) -> Bool {
        label == "5h" || label == "7d"
    }

    private func formatDuration(_ interval: TimeInterval) -> String {
        let totalMinutes = Int(interval) / 60
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours >= 24 {
            let days = hours / 24
            let remainHours = hours % 24
            return "\(days)d \(remainHours)h"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    private func formatValue(_ value: Double, unit: UsageUnit) -> String {
        switch unit {
        case .dollars:
            return String(format: "$%.2f", value)
        case .tokens:
            if value >= 1_000_000 {
                return String(format: "%.1fM", value / 1_000_000)
            } else if value >= 1_000 {
                return String(format: "%.0fK", value / 1_000)
            }
            return String(format: "%.0f", value)
        case .requests:
            return String(format: "%.0f", value)
        case .percent:
            return String(format: "%.0f%%", value)
        }
    }
}

struct MiniBarView: View {
    let data: UsageData
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.gray.opacity(0.2))
                if let weekly = data.weeklyUsage, weekly.percentage > 0 {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(data.service.lightColor)
                        .frame(width: geo.size.width * weekly.percentage)
                }
                RoundedRectangle(cornerRadius: 2)
                    .fill(data.service.darkColor)
                    .frame(width: geo.size.width * data.fiveHourUsage.percentage)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .strokeBorder(Color.white, lineWidth: 1 / max(displayScale, 1))
            )
        }
    }
}

/// Small capsule button for the popover footer (caption2 text, subtle fill, accent tint when pending).
private struct FooterUpdateButtonStyle: ButtonStyle {
    let isPending: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let tint = isPending ? Color.accentColor : Color.secondary
        return configuration.label
            .font(.caption2)
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            // The capsule extends 2pt above/below the text line without adding layout height,
            // so the footer stays as tall as the plain version line it replaces.
            .background(
                Capsule()
                    .fill(tint.opacity(configuration.isPressed ? 0.28 : (isPending ? 0.18 : 0.12)))
                    .padding(.vertical, -2)
            )
            .overlay(
                Capsule()
                    .strokeBorder(tint.opacity(0.35), lineWidth: 0.5)
                    .padding(.vertical, -2)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(Capsule())
    }
}
