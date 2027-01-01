import Foundation
@testable import CswapCore

let from = "a@example.com"
let to = "b@example.com"
let third = "c@example.com"

let start = ISO8601DateFormatter().date(from: "2026-12-28T08:00:00+08:00")!
let weeklyReset = "2026-12-28T14:00:00+08:00"

/// One account row in the shape `cswap list --json` prints.
/// `email` can have the organization after a space, as `AccountID` stores it: two accounts can share an email address.
struct Row {
    var email: String
    var five: Double?
    var seven: Double?
    var scoped: Double?
    var status = "ok"
    var fiveResets = "2026-12-28T12:00:00+08:00"
    var sevenResets: String? = weeklyReset
    var plan: String?
    var alias: String?
    var isDisabled = false
    var loginEnds: Date?

    var json: [String: Any] {
        var usage: [String: Any] = [:]
        // cswap leaves the time out while a window has not begun.
        if let five { usage["fiveHour"] = fiveResets.isEmpty ? ["pct": five] : ["pct": five, "resetsAt": fiveResets] as [String: Any] }
        if let seven {
            var window: [String: Any] = ["pct": seven]
            if let sevenResets { window["resetsAt"] = sevenResets }
            usage["sevenDay"] = window
        }
        if let scoped { usage["scoped"] = [["name": "Fable", "pct": scoped]] }
        let id = email.split(separator: " ", maxSplits: 1).map(String.init)
        var row: [String: Any] = ["email": id[0], "usageStatus": status, status == "ok" ? "usage" : "lastGoodUsage": usage]
        if id.count > 1 { row["organizationUuid"] = id[1] }
        if let plan { row["plan"] = ["label": plan] }
        if let alias { row["alias"] = alias }
        if isDisabled { row["disabled"] = true }
        if let loginEnds { row["loginExpiresAt"] = SwitchAt.timestamp(loginEnds) }
        return row
    }
}

func listJSON(active: String?, _ rows: [Row]) -> String {
    let accounts = rows.enumerated().map { index, row in
        row.json.merging(["number": index + 1, "active": row.email == active]) { $1 }
    }
    return jsonString(["schemaVersion": 1, "accounts": accounts])
}

/// `from` at `a` percent and `to` at `b` percent of their 7-day windows.
func usage(_ a: Double, _ b: Double = 5, active: String? = from) -> String {
    listJSON(active: active, [Row(email: from, seven: a), Row(email: to, seven: b), Row(email: third, seven: 0)])
}

func accounts(_ json: String) -> [Account] {
    try! JSONDecoder().decode(ListPayload.self, from: Data(json.utf8)).accounts
}

/// A fake cswap that plays back `list` responses in order (the last one repeats)
/// and records every call. `switch` responses play back the same way. It never starts a process.
/// Never replace it with the real cswap: frequent account switching can get accounts flagged.
final class ScriptedCswap: CommandRunner, @unchecked Sendable {
    private var lists: [StubRunner.Response]
    private var onSwitch: [StubRunner.Response]
    /// Runs after a `list` call is recorded and before it answers.
    var onRead: () -> Void = {}
    var onSwitchCall: () -> Void = {}
    private(set) var calls: [[String]] = []
    private(set) var timeouts: [TimeInterval] = []

    init(_ lists: [StubRunner.Response], onSwitch: [StubRunner.Response] = [.result(0, #"{"schemaVersion":1,"switched":true}"#)]) {
        self.lists = lists
        self.onSwitch = onSwitch
    }

    /// Answers `before` to every `list` until that many switches were made, and `after` from then on.
    func lists(until count: Int, _ before: String, then after: String) {
        onRead = { [unowned self] in lists = [.result(0, switches.count < count ? before : after)] }
    }

    var switches: [[String]] { calls.filter { $0.first != "list" } }
    var reads: Int { calls.count - switches.count }

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        calls.append(arguments)
        timeouts.append(timeout)
        if arguments.first == "list" { onRead() } else { onSwitchCall() }
        let response = arguments.first == "list" ? Self.next(&lists) : Self.next(&onSwitch)
        switch response {
        case .result(let code, let out): return CommandResult(exitCode: code, stdout: Data(out.utf8))
        case .failure(let failure): throw failure
        }
    }
}

extension ScriptedCswap {
    fileprivate static func next(_ responses: inout [StubRunner.Response]) -> StubRunner.Response {
        responses.count > 1 ? responses.removeFirst() : responses[0]
    }
}

/// Runs `switch-at` against a fake cswap, with a clock that only `sleep` moves.
final class SwitchAtHarness {
    let cswap: ScriptedCswap
    private(set) var clock = start
    private(set) var sleeps: [TimeInterval] = []
    private(set) var lines: [String] = []
    private(set) var switchTimes: [Date] = []
    private(set) var notices: [SwitchNotice] = []
    /// Claude Code's session logs. Empty until `stop`.
    let logs = FakeLogs()
    private(set) lazy var limits = LimitErrorSearch(folder: logs.folder)
    /// The switches of the queue and of `switch-at`. Empty.
    let store = QueueStore(folder: temporaryDirectory().appendingPathComponent(".cswap"))

    init(_ cswap: ScriptedCswap) {
        self.cswap = cswap
        cswap.onSwitchCall = { [unowned self] in switchTimes.append(clock) }
    }

    var beforeRead: () -> Void {
        get { cswap.onRead }
        set { cswap.onRead = newValue }
    }

    /// Claude Code logs that the weekly limit of `from` stopped a request.
    func stop(at date: Date? = nil) {
        logs.write([FakeLogs.limitError(FakeLogs.limitText(resets: start + 6 * 3600), at: date ?? clock)], at: clock)
    }

    func advance(_ seconds: TimeInterval) { clock += seconds }

    var subject: SwitchAt {
        SwitchAt(
            reader: Reader(runner: cswap, platformSupported: true),
            switcher: AccountSwitcher(runner: cswap),
            now: { self.clock },
            sleep: { self.sleeps.append($0); self.clock += $0 },
            log: { self.lines.append($0) },
            store: store,
            announce: { self.notices.append($0) }
        )
    }

    func run(at: Double = 99, until: Date? = nil, interval: TimeInterval = 60, dryRun: Bool = false,
             from: String = from, to: String = to) -> SwitchAtOutcome {
        subject.run(SwitchAtOptions(from: from, to: to, at: at, until: until, interval: interval, dryRun: dryRun), limits: limits)
    }
}
