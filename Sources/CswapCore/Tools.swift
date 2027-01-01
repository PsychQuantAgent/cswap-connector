import Foundation

/// Result of one MCP tool call, independent of the MCP SDK so it can be tested directly.
public struct ToolOutput: Equatable, Sendable {
    public let texts: [String]
    public let isError: Bool

    public init(texts: [String], isError: Bool) {
        self.texts = texts
        self.isError = isError
    }
}

/// The tools for the usage and for cswap's settings. There is intentionally no tool that switches
/// accounts or changes a setting of cswap.
public enum UsageTools {
    public static let usageName = "cswap_usage"
    public static let previewName = "cswap_switch_preview"
    public static let settingsName = "cswap_settings"

    public static let usageDescription =
        "List every cswap account with its active marker, plan, and 5-hour / 7-day / per-model usage and reset times, and an estimate of when the active one reaches 100%. Read-only."
    public static let previewDescription =
        "Preview which account cswap's own auto-switch strategy would move to right now, without switching. When that account has a small plan (Pro, Team, Free) and there is no reason against one with a larger plan, that one is named instead. Read-only; the user decides."
    public static let settingsDescription =
        "Show cswap's auto-switch settings (switch thresholds, strategy, models), each account's own threshold, and which accounts are disabled. Values are as cswap reports them; it does not say which line applies to an account or whether auto-switch is running. Read-only."

    public static func usage(reader: Reader, block: AccountsBlock = AccountsBlock(), tracker: UsageTracker? = nil) -> ToolOutput {
        let (reading, estimate) = tracker?.estimate(quick: false) { reader.accounts() } ?? (reader.accounts(), nil)
        switch reading {
        case .failure(let failure):
            return ToolOutput(texts: [failOpenLine(failure)], isError: true)
        case .success(let accounts):
            return ToolOutput(texts: [block.render(accounts, estimate: estimate), accountsJSON(accounts, block: block)], isError: false)
        }
    }

    /// `hints` know what the user has set for single accounts. Without them cswap's choice is passed on as it is.
    public static func preview(reader: Reader, hints: QueueHints? = nil, now: Date = Date()) -> ToolOutput {
        // Two reads, with the time of little more than one.
        let reader = reader.within(StopFailureHook.readTime)
        switch reader.switchPreview() {
        case .failure(let failure):
            return ToolOutput(texts: [failOpenLine(failure)], isError: true)
        case .success(.switchTo(let target, let trigger)):
            // When the accounts cannot be read, cswap's own choice is still an answer.
            let accounts = (try? reader.accounts().get()) ?? []
            let choice = AccountChoice.between(target, and: accounts, hints?.settings(accounts, now), now)
            return ToolOutput(texts: ["switch\n" + choice.text(trigger: trigger)], isError: false)
        case .success(.noSwitch(let reason)):
            return ToolOutput(texts: ["no-switch: cswap would stay on the current account (\(reason))."], isError: false)
        case .success(.blocked):
            return ToolOutput(texts: ["blocked: cswap wants to move but no account has quota left."], isError: false)
        }
    }

    /// Makes two cswap calls. If either fails, the result is that failure alone.
    public static func settings(reader: Reader) -> ToolOutput {
        let result = reader.settings().flatMap { settings in
            reader.accounts().map { accounts in (settings, accounts) }
        }
        switch result {
        case .failure(let failure):
            return ToolOutput(texts: [failOpenLine(failure)], isError: true)
        case .success(let (settings, accounts)):
            return ToolOutput(
                texts: [SettingsBlock.render(settings, accounts: accounts), SettingsBlock.json(settings, accounts: accounts)],
                isError: false
            )
        }
    }

    static func accountsJSON(_ accounts: [Account], block: AccountsBlock) -> String {
        func window(_ w: UsageWindow?) -> Any {
            guard let w else { return NSNull() }
            return ["pct": w.pct.map { $0 as Any } ?? NSNull(), "resetsAt": w.resetsAt ?? NSNull()] as [String: Any]
        }
        let rows: [[String: Any]] = accounts.map { a in
            let usage = (a.usageStatus == nil || a.usageStatus == "ok") ? a.usage : a.lastGoodUsage
            return [
                "number": a.number,
                "email": a.email,
                "active": a.active ?? false,
                "plan": a.plan?.label ?? NSNull(),
                "usageStatus": a.usageStatus ?? NSNull(),
                "loginExpiresAt": a.loginExpiresAt.map { $0.text as Any } ?? NSNull(),
                "fiveHour": window(usage?.fiveHour),
                "sevenDay": window(usage?.sevenDay),
                "scoped": (usage?.scoped ?? []).map { ["name": $0.name ?? NSNull(), "pct": $0.pct.map { $0 as Any } ?? NSNull(), "resetsAt": $0.resetsAt ?? NSNull()] as [String: Any] },
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}
