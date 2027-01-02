import Foundation
@testable import CswapCore

let a = from, b = to, c = third
/// The weekly resets of a, b and c: Friday, Saturday and Sunday at 08:00.
let resetOf = [a: start + 4 * 86400, b: start + 5 * 86400, c: start + 6 * 86400, aTeam: start + 6.5 * 86400]

/// Two accounts with the email address of a, written as `AccountID` stores them.
let aHome = "\(a) org-home", aTeam = "\(a) org-team"

extension AccountID {
    init(_ stored: String) { self.init(stored: stored) }
}

extension String {
    /// For a text that is broken into lines.
    var oneLine: String { split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}

extension Queue.Entry {
    /// The identity, as it is stored.
    var email: String { id.stored }
}

extension Queue {
    init(_ ids: [String], inUse: String, now: Date) { self.init(ids.map { AccountID($0) }, inUse: AccountID(inUse), now: now) }
    /// The identities, as they are stored.
    var emails: [String] { accounts.map(\.id.stored) }
    /// Without an attempt.
    func noting(_ list: [Account], _ now: Date) -> (queue: Queue, made: Attempt?) { noting(list, now, line: nil, last: nil) }
}

extension AccountSwitcher {
    /// With an empty history of its own.
    func attempt(_ to: AccountID, in before: [Account], reader: Reader) -> Attempt {
        let store = QueueStore(folder: temporaryDirectory()), line = SwitchRecord(at: start, from: AccountID(a), to: to, why: "x", by: .queue)
        store.put(line)
        return attempt(to, in: before, reader: reader, line: line, store: store, now: { start })
    }
}

extension QueueSwitch {
    /// A list that was read just now.
    func note(_ accounts: [Account]) { updater()(accounts) }
}

/// The account list of cswap. `used` are percentages of the 7-day windows: nil is unknown, missing is 5%.
func queueList(active: String?, _ used: [String: Double?], resets: [String: Date?] = [:], five: [String: (used: Double, reset: Date)] = [:],
               missing: Set<String> = [], keys: [String] = [a, b, c], plans: [String: String] = [:], aliases: [String: String] = [:], disabled: Set<String> = [], models: [String: Double] = [:],
               expired: Set<String> = [], loginEnds: [String: Date] = [:]) -> String {
    listJSON(active: active, keys.filter { !missing.contains($0) }.map { email in
        let percent = expired.contains(email) ? nil : used[email] ?? 5
        let reset = resets[email] ?? resetOf[email] ?? resetOf[String(email.prefix { $0 != " " })]!
        return Row(email: email, five: five[email]?.used, seven: percent ?? 50, scoped: models[email], status: expired.contains(email) ? "relogin_required" : percent == nil ? "unavailable" : "ok",
                   fiveResets: five[email].map { SwitchAt.timestamp($0.reset) } ?? "", sevenResets: reset.map(SwitchAt.timestamp),
                   plan: plans[email], alias: aliases[email], isDisabled: disabled.contains(email), loginEnds: loginEnds[email])
    })
}

/// Runs the queue against a cswap that behaves: `switch` makes the named account active.
/// Never replace it with the real cswap: frequent account switching can get accounts flagged.
/// The files are real, in a temporary folder. The clock moves only when a test moves it.
final class QueueHarness: CommandRunner, @unchecked Sendable {
    /// How one `cswap switch` goes.
    enum Behaviour { case works, fails, timesOut, worksButTimesOut }
    /// Where the program can be stopped: what is stored then differs each time.
    enum Moment { case listing, switching, switched, telling }

    let root = temporaryDirectory()
    let launchctl = FakeLaunchctl()
    let logs = FakeLogs()
    private let lock = NSRecursiveLock()
    var clock = start
    var active: String? = a
    var used: [String: Double?] = [a: 50, b: 40, c: 20]
    var resets: [String: Date?] = [:]
    var five: [String: (used: Double, reset: Date)] = [:]
    var missing: Set<String> = [], disabled: Set<String> = []
    /// Accounts that cswap cannot use until they are signed in again, and the ends of the other logins.
    var expired: Set<String> = [], loginEnds: [String: Date] = [:]
    /// How much of the week is used for Fable.
    var models: [String: Double] = [:]
    /// The accounts in the order of their numbers, from 1, as `AccountID` stores them.
    var keys = [a, b, c]
    var plans: [String: String] = [:], aliases: [String: String] = [:]
    /// A cswap that activates another account than the one it was told to.
    var activates: [String: String] = [:]
    var readable = true
    var behaviour: [Behaviour] = []
    /// Runs once, in the next `cswap list`: what it answers is from before that.
    var onRead: (() -> Void)?
    /// Runs in `cswap switch`, before it answers.
    var onSwitch: () -> Void = {}
    var onMoment: (Moment) -> Void = { _ in }
    private(set) var switches: [String] = []
    /// What cswap was called with.
    private(set) var numbers: [Int] = []
    private(set) var reads = 0
    private(set) var notices: [SwitchNotice] = []
    /// The number of the account that `cswap auto --dry-run` would take.
    var proposes: Int?

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        lock.lock(); defer { lock.unlock() }
        if arguments.first == "list" {
            reads += 1
            onMoment(.listing)
            guard readable else { throw CommandFailure.timedOut }
            let list = json, meanwhile = onRead
            onRead = nil
            meanwhile?()
            return CommandResult(exitCode: 0, stdout: Data(list.utf8))
        }
        if arguments == Reader.dryRunArguments {
            let target = proposes.map { #"{"schemaVersion":1,"event":"switch","trigger":"at-limit","to":{"number":\#($0),"email":"\#(AccountID(stored: keys[$0 - 1]).email)"},"dryRun":true}"# }
            return CommandResult(exitCode: target == nil ? 3 : 0, stdout: Data((target ?? #"{"schemaVersion":1,"event":"poll"}"#).utf8))
        }
        precondition(arguments.first == "switch", "the queue may only list and switch")
        let number = Int(arguments[1])!, target = keys.filter { !missing.contains($0) }[number - 1]
        numbers.append(number)
        switches.append(target)
        onSwitch()
        onMoment(.switching)
        defer { onMoment(.switched) }
        switch behaviour.isEmpty ? .works : behaviour.removeFirst() {
        case .works: active = activates[target] ?? target
        case .fails: return CommandResult(exitCode: 1, stdout: Data(#"{"schemaVersion":1,"error":{"message":"Keychain locked"}}"#.utf8))
        case .timesOut: throw CommandFailure.timedOut
        case .worksButTimesOut: active = target; throw CommandFailure.timedOut
        }
        return CommandResult(exitCode: 0, stdout: Data(#"{"schemaVersion":1,"switched":true}"#.utf8))
    }

    // MARK: - What is tested

    let environment = [QueueAgent.labelVariable: "com.example.queue-test"]
    var data: URL { root.appendingPathComponent("data") }
    var launchAgents: URL { root.appendingPathComponent("LaunchAgents") }
    var store: QueueStore { QueueStore(folder: root.appendingPathComponent("config/.cswap")) }
    var program = "/data/versions/0.8.0/cswap-connector"
    var agent: QueueAgent {
        QueueAgent(dataRoot: data, environment: environment, binary: program, cswap: "/opt/tools/cswap", launchAgents: launchAgents, runner: launchctl, uid: 501, sleep: { _ in })
    }
    /// Answers for the program of 0.7.0.
    lazy var oldProgram = StubRunner(["print": .result(Launchctl.notFound, "")])
    var old: OldRegistration { OldRegistration(dataRoot: data, environment: environment, launchAgents: launchAgents, runner: oldProgram, uid: 501, sleep: { _ in }) }
    var reports: EndReports { EndReports(root: data, label: "com.example.queue-test") }
    var reader: Reader { Reader(runner: self, platformSupported: true) }
    var subject: QueueSwitch {
        QueueSwitch(store: store, reader: reader, switcher: AccountSwitcher(runner: self), agent: agent, old: old, reports: reports, logs: logs.folder,
                    announce: { self.onMoment(.telling); self.notices.append($0); return NoticeStore(root: self.data).write($0) }, now: { self.clock })
    }
    var hints: QueueHints { QueueHints(store: store, dataRoot: data, pluginRoot: "/plugin", now: { self.clock }) }
    func hook(isScript: Bool = false) -> QueueAskHook {
        QueueAskHook(queue: subject, hints: hints, isScript: isScript)
    }

    init() { try! FileManager.default.createDirectory(at: data, withIntermediateDirectories: true) }

    // MARK: - Shorthands

    /// A stored queue, without a read of cswap that a test would have to count.
    func set(_ emails: [String]? = nil, _ change: (inout Queue) -> Void = { _ in }) {
        var queue = Queue(emails ?? keys, inUse: active ?? a, now: clock).noting(list, clock).queue
        queue.readAt = clock - Queue.lookEvery
        change(&queue)
        store.withLock(waiting: 1, creating: true) {
            store.save(queue)
            store.setNextLook(clock)
        }
    }

    /// A reminder as if it had been set long ago: what has passed already counts as news.
    func remind(_ account: String = a, _ at: [Double] = [80], beforeReset: Bool = false) {
        store.withLock(waiting: 1, creating: true) {
            var limits = try! store.readLimits().get()
            var entry = limits.accounts.of(AccountID(account)) ?? AccountLimits.Entry(account: AccountID(account))
            entry.reminder = AccountReminder(at: at, beforeReset: beforeReset)
            limits.accounts = limits.accounts.replacing(AccountID(account), with: entry)
            _ = store.save(limits)
        }
    }

    private var json: String { queueList(active: active, used, resets: resets, five: five, missing: missing, keys: keys, plans: plans, aliases: aliases, disabled: disabled, models: models, expired: expired, loginEnds: loginEnds) }
    var list: [Account] { accounts(json) }
    var queue: Queue? { store.queue }
    func pass(minutes: Double) { clock += minutes * 60 }

    /// A personal and a team account with the email address of a, and b.
    func shareOneEmail(teamPlan: String? = "Team") {
        keys = [aHome, b, aTeam]
        active = aHome
        plans = [aHome: "Max 20x", b: "Max 20x"]
        plans[aTeam] = teamPlan
        used = [aHome: 50, b: 40, aTeam: 20]
    }
    var history: [SwitchRecord] { store.lastSwitches(100) }

    /// One end of an answer. Returns the line that the user sees, or nil.
    func breakLine(_ session: String = "s1", input: HookInput? = nil) -> String? {
        let output = hook().handle(input ?? HookInput(sessionID: session, error: nil, backgroundTasks: 0, sessionCrons: 0))
        guard !output.isEmpty else { return nil }
        let object = try! JSONSerialization.jsonObject(with: Data(output.utf8)) as! [String: Any]
        precondition(object.count == 1, "only systemMessage, or Claude would go on")
        return object["systemMessage"] as? String
    }

    /// One look of launchd, as if the last reading were old enough for the next one.
    func stepNow() -> Bool {
        if var queue = store.queue {
            queue.readAt = min(queue.readAt ?? clock, clock - LookTimes.far)
            queue.lookedAt = queue.readAt
            store.withLock(waiting: 1) { _ = store.save(queue) }
        }
        return subject.step()
    }

    /// Claude Code logs that the weekly limit of this account stopped a request.
    func stop(_ email: String) {
        logs.write([FakeLogs.limitError(FakeLogs.limitText(resets: (resets[email] ?? resetOf[email]!)!), at: clock)], at: clock)
    }
}
