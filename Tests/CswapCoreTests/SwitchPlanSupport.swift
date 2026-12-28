import Foundation
@testable import CswapCore

let a = from, b = to, c = third
let farReset = "2027-01-04T08:00:00+08:00"
let planEnd = start + 48 * 3600

func makePlan(_ leaves: [LeaveCondition] = [.usage(99), .usage(99), .usage(99)], until: Date = planEnd) -> SwitchPlan {
    SwitchPlan(steps: zip([a, b, c], leaves).map { SwitchPlan.Step(email: $0, leave: $1) }, until: until, interval: 60)
}

/// The accounts a, b and c at these percentages of their 7-day windows. nil means unreadable usage.
func planUsage(active: String?, _ used: [Double?], firstResets: String? = farReset, resets: [String: Date?] = [:],
               five: [String: (used: Double, reset: Date)] = [:]) -> String {
    listJSON(active: active, zip([a, b, c], used).map {
        Row(email: $0, five: five[$0]?.used, seven: $1 ?? 50, status: $1 == nil ? "unavailable" : "ok",
            fiveResets: five[$0].map { SwitchAt.timestamp($0.reset) } ?? "",
            sevenResets: resets[$0].map { $0.map(SwitchAt.timestamp) } ?? ($0 == a ? firstResets : farReset))
    })
}

/// Runs a plan against a cswap that behaves: `switch` makes the named account active.
/// Never replace it with the real cswap: frequent account switching can get accounts flagged.
/// The clock moves only with `sleep`. The progress file is real, in a temporary directory.
final class PlanHarness: CommandRunner, @unchecked Sendable {
    struct Crash: Error {}
    /// How one `cswap switch` goes.
    enum SwitchBehaviour { case works, fails, timesOut, worksButTimesOut }

    let store = PlanProgressStore(root: temporaryDirectory(), label: "com.example.plan-test")
    var clock = start
    var active: String? = a
    var used: [Double?] = [50, 5, 5]
    /// The 7-day reset of a.
    var firstResets: String? = farReset
    /// The 7-day resets of any account, instead of a far one. nil: cswap gives none.
    var resets: [String: Date?] = [:]
    /// The 5-hour windows, for accounts that have one.
    var five: [String: (used: Double, reset: Date)] = [:]
    /// Claude Code's session logs. Empty until `stop` or `log`.
    let logs = FakeLogs()
    private(set) lazy var limits = LimitErrorSearch(folder: logs.folder)
    var looks: Int { limits.looks }
    private var logged: Set<String> = []
    private(set) var questions: [String] = []
    private(set) var notices: [SwitchNotice] = []
    var readable = true
    var behaviour: [SwitchBehaviour] = []
    /// How long each `cswap switch` runs.
    var switchTakes: TimeInterval = 0
    /// Runs before each read, to move usage or time on.
    var beforeRead: () -> Void = {}
    private(set) var switches: [String] = []
    private(set) var switchTimes: [Date] = []
    private(set) var reads = 0
    private(set) var lines: [String] = []

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        if arguments.first == "list" {
            reads += 1
            if reads > 10_000 { fatalError("the plan never ends") }
            beforeRead()
            guard readable else { throw CommandFailure.timedOut }
            return CommandResult(exitCode: 0, stdout: Data(planUsage(active: active, used, firstResets: firstResets, resets: resets, five: five).utf8))
        }
        let target = arguments[1]
        switches.append(target)
        switchTimes.append(clock)
        clock += switchTakes
        switch behaviour.isEmpty ? .works : behaviour.removeFirst() {
        case .works: active = target
        case .fails: return CommandResult(exitCode: 1, stdout: Data(#"{"schemaVersion":1,"error":{"message":"Keychain locked"}}"#.utf8))
        case .timesOut: throw CommandFailure.timedOut
        case .worksButTimesOut: active = target; throw CommandFailure.timedOut
        }
        return CommandResult(exitCode: 0, stdout: Data(#"{"schemaVersion":1,"switched":true}"#.utf8))
    }

    var subject: SwitchAt {
        SwitchAt(reader: Reader(runner: self, platformSupported: true), switcher: AccountSwitcher(runner: self),
                 now: { self.clock }, sleep: { self.clock += $0 }, log: { self.lines.append($0) }, announce: { self.notices.append($0) })
    }

    @discardableResult
    func resume(_ plan: SwitchPlan = makePlan()) -> PlanProgress { subject.resume(plan, store: store, limits: limits, ask: { self.questions.append($0) }) }

    /// Claude Code logs that the weekly limit of this account stopped a request. Once per account.
    func stop(_ email: String, at date: Date? = nil) {
        let reset = resets[email].flatMap { $0 } ?? AccountsBlock.parseDate(email == a ? firstResets ?? farReset : farReset)!
        log(FakeLogs.limitText(resets: reset), at: date, once: email)
    }

    /// Claude Code logs a limit error with this text, once per `key`.
    func log(_ text: String, at date: Date? = nil, once key: String = "") {
        guard logged.insert(key).inserted else { return }
        logs.write([FakeLogs.limitError(text, at: date ?? clock)], at: clock)
    }

    func at(_ hours: Double) -> Bool { clock >= start + hours * 3600 }
}
