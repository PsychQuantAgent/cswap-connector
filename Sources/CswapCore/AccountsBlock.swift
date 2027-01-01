import Foundation

/// Renders the `cswap accounts` block shared by SessionStart and the `cswap_usage` tool.
public struct AccountsBlock: Sendable {
    public static let header = "cswap accounts"

    let timeZone: TimeZone
    var now: @Sendable () -> Date = { Date() }

    public init(timeZone: TimeZone = .current) {
        self.timeZone = timeZone
    }

    public func render(_ accounts: [Account]) -> String { render(accounts, estimate: nil) }

    func render(_ accounts: [Account], estimate: UsageEstimate?) -> String {
        ([Self.header] + accounts.flatMap { account in
            // The last recorded account is another one when the usage of the active one cannot be read.
            let shown = account.active == true ? estimate.flatMap { $0.account.isSame(as: account.id) ? $0 : nil } : nil
            return [line(for: account)] + (shown.map { ["    \($0.text(format))"] } ?? [])
        }).joined(separator: "\n")
    }

    public func line(for account: Account) -> String {
        var parts = [account.heading]
        if let label = account.plan?.label { parts.append(label) }

        if account.usageStatus == nil || account.usageStatus == "ok", let usage = account.usage {
            parts.append(contentsOf: windows(usage))
        } else if let stale = account.lastGoodUsage {
            let minutes = Int((account.lastGoodAgeSeconds ?? 0) / 60)
            parts.append(contentsOf: windows(stale))
            parts[parts.count - 1] += " (as of \(minutes) min ago)"
        } else {
            parts.append("usage unavailable (\(account.usageError ?? "unknown"))")
        }
        if !account.isDisabled {
            switch Login(account, now()) {
            case .expired?: parts.append("sign in again: `cswap login \(account.number)`")
            case .ends(let end)?: parts.append("login ends \(format(end))")
            case nil: break
            }
        }
        return parts.joined(separator: " · ")
    }

    func windows(_ usage: Usage) -> [String] {
        var out: [String] = []
        if let five = usage.fiveHour { out.append(entry("5h", five)) }
        if let seven = usage.sevenDay { out.append(entry("7d", seven)) }
        for scoped in usage.scoped ?? [] { out.append(entry(scoped.name ?? "model", scoped)) }
        if out.isEmpty { out.append("no usage windows reported") }
        return out
    }

    func entry(_ label: String, _ window: UsageWindow) -> String {
        let pct = window.pct.map(Self.formatPercent) ?? "n/a"
        guard let reset = window.resetsAt.flatMap(Self.parseDate) else { return "\(label) \(pct)" }
        return "\(label) \(pct) (resets \(format(reset)))"
    }

    func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func formatPercent(_ value: Double) -> String {
        String(format: value.rounded() == value ? "%.0f%%" : "%.1f%%", value)
    }

    /// cswap writes ISO-8601 with up to microsecond fractions and an offset;
    /// fractions are dropped (display precision is minutes).
    static func parseDate(_ text: String) -> Date? {
        let trimmed = text.contains(".") ? text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression) : text
        return dates.date(from: trimmed)
    }

    /// Making one takes far longer than using it. It may be used by several threads, and is never changed.
    private nonisolated(unsafe) static let dates = ISO8601DateFormatter()
}

extension Account {
    /// How every account line starts, e.g. `* 3 c@example.com (active)`.
    var heading: String {
        active == true ? "* \(number) \(email) (active)" : "- \(number) \(email)"
    }
}
