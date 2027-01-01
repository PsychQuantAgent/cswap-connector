import Foundation
import Testing
@testable import CswapCore

private let hour: TimeInterval = 3600, day: TimeInterval = 86400

/// How far each account may be used, for how long, and what is shown of it.
struct AccountLimitTests {
    let h = QueueHarness()

    @discardableResult
    func run(_ line: String) -> SwitchAtOutcome {
        h.subject.run(line.split(separator: " ").map { ["a": a, "b": b, "c": c][String($0)] ?? String($0) })
    }

    /// A queue that goes on, where a is in use.
    func goOn(_ limit: String? = nil) {
        h.set { $0.rules.goOnWithoutAnswer = true }
        if let limit { #expect(run(limit).exit == .switched) }
    }

    /// One look of launchd with this usage of the account in use.
    func look(at used: Double) -> String? {
        h.used[h.active!] = used
        _ = h.subject.step()
        return h.active
    }

    func looked(minutes: Double = 11) -> String? {
        h.pass(minutes: minutes)
        return h.breakLine()
    }

    // MARK: - A limit of its own

    // spectra-scenario: account-limits / The queue asks at the limit / Asked at 80 and 85
    @Test func `The queue asks at the limit for the last time`() throws {
        h.set()
        run("limit a 85")
        var lines: [Double: String] = [:]
        for used in [79.0, 81, 86, 96, 99] {
            h.used[a] = used
            lines[used] = looked()
        }
        #expect(lines.keys.sorted() == [81, 86])
        #expect(lines[81]?.contains("limit") == false && lines[86]?.contains("its own limit is 85%") == true)
    }

    // spectra-scenario: account-limits / A queue that goes on / Left at 85 percent
    @Test func `A queue that goes on leaves an account at its limit`() {
        goOn("limit a 85")
        #expect(look(at: 84) == a && look(at: 85) == b)
        #expect(h.history.last?.why == "\(a) had used 85%")
    }

    // spectra-scenario: account-limits / A queue that goes on / Used up although the queue leaves at 98
    @Test func `An account that may be used up is left only at the real limit`() {
        goOn("limit a 100")
        #expect(look(at: 98.5) == a && look(at: 99.5) == a)
        h.pass(minutes: 2)
        h.stop(a)
        #expect(look(at: 100) == b)
    }

    // spectra-scenario: account-limits / The limit rises / Until 95 percent on the last day
    @Test func `On the last day the second step holds`() {
        h.resets[a] = start + 23 * hour
        goOn("limit a 85 --last-day 95")
        #expect(look(at: 90) == a && look(at: 95) == b)
    }

    // spectra-scenario: account-limits / The limit rises / The last hour
    @Test func `In the last hour the account is used up, unless that hour has a limit`() {
        h.resets[a] = start + 40 * 60
        goOn("limit a 85")
        #expect(look(at: 97) == a)
        run("limit a 85 --last-hour 96")
        #expect(look(at: 97) == b)
    }

    @Test func `A queue that waits asks in the last hour only at a limit for that hour`() {
        h.resets[a] = start + 50 * 60
        h.set()
        run("limit a 85")
        h.used[a] = 97
        #expect(looked() == nil)
        run("limit a 85 --last-hour 96")
        #expect(looked()?.contains("its own limit is 96%") == true)
    }

    // spectra-scenario: account-limits / The 5-hour window / 90 percent of 5 hours
    @Test func `The limit is not for the 5-hour window`() {
        goOn("limit a 60")
        h.five[a] = (90, start + 3 * hour)
        #expect(look(at: 20) == a)
        h.five[a] = (98, start + 3 * hour)
        #expect(look(at: 20) == b)
    }

    @Test func `The 5-hour usage of an account does not reach its own limit`() {
        h.set()
        run("limit b 60")
        h.five[b] = (70, start + 3 * hour)
        #expect(run("show").line.contains("Next      2 \(b)") && h.queue?.next(h.clock)?.id == AccountID(b))
    }

    // spectra-scenario: account-limits / A limit that is not possible / Refused limits
    @Test func `A limit that is not possible is refused`() {
        h.set()
        for line in ["9", "99.95", "101", "85 --last-day 80", "85 --last-hour 80", "nan", "inf", "x", "85 --none", ""] {
            let outcome = run("limit b \(line)")
            #expect(outcome.exit == .badArguments && !outcome.line.contains("\n"), "\(line): \(outcome.line)")
        }
        #expect(h.queue?.limits.isEmpty == true && !FileManager.default.fileExists(atPath: h.store.limitsFile.path))
        for line in ["10", "99.9", "100", "85 --last-day 85 --last-hour 85"] { #expect(run("limit b \(line)").exit == .switched) }
    }

    @Test func `Only an account of cswap can have a limit, and it need not be in the queue`() {
        h.set([a, b])
        #expect(run("limit d@example.com 80").line.contains("is not in `cswap list`"))
        #expect(run("limit c 80").exit == .switched && h.queue?.limits.of(AccountID(c))?.always == AccountLimit(80))
        #expect(run("limit b --none").line.contains("has no limit of its own"))
    }

    /// The question was asked at 81% already, and the new limit is below that.
    @Test func `A limit below what is used is asked about at once`() {
        h.set()
        h.used[a] = 81
        #expect(looked() != nil && looked() == nil)
        run("limit a 60")
        #expect(looked()?.contains("its own limit is 60%") == true && looked() == nil)
    }

    // spectra-scenario: account-limits / The limit becomes lower / Taken back to 60 percent
    @Test func `A limit that undo makes lower is asked about at once`() {
        h.set()
        run("limit a 60")
        run("limit a 85")
        h.used[a] = 81
        #expect(looked() != nil && looked() == nil)
        run("undo")
        #expect(looked()?.contains("its own limit is 60%") == true && looked() == nil)
        // Another change does not ask again.
        run("limit b 70")
        #expect(looked() == nil)
    }

    // spectra-scenario: account-limits / The limit becomes lower / The percentage of the queue
    @Test func `A lower percentage of the queue is asked about at once`() {
        h.set()
        h.used[a] = 81
        #expect(looked() != nil && looked() == nil)
        run("rules --leave-at 60")
        #expect(looked() != nil && looked() == nil)
    }

    // MARK: - Offered again

    // spectra-scenario: account-limits / Passed over and offered again / 85 percent, and 95 on the last day
    @Test func `An account is offered again when its limit rises`() {
        h.set()
        h.used[b] = 85
        run("limit b 85 --last-day 95")
        h.clock = resetOf[b]! - 30 * hour
        h.resets[a] = resetOf[b]! + 2 * day
        #expect(run("show").line.contains("85%  at its limit of 85%,") && h.queue?.next(h.clock)?.id == AccountID(c))
        h.clock = resetOf[b]! - 20 * hour
        #expect(run("show").exit == .switched && h.queue?.next(h.clock)?.id == AccountID(b))
    }

    // spectra-scenario: account-limits / Little may be used / 82 of 90 percent
    @Test func `An account of which little may be used is passed over`() {
        h.used[b] = 82
        h.set()
        run("limit b 90")
        let line = run("show").line
        #expect(line.oneLine.contains("82% less than 10% may still be used, up to its limit of 90%,") && h.queue?.next(h.clock)?.id == AccountID(c))
    }

    // spectra-scenario: account-limits / Quota that has become free expires / Ten percent for the last day
    @Test func `Quota that has become free is asked about`() {
        h.resets = [a: start + 4 * day, b: start + 30 * hour]
        h.used[b] = 85
        h.set()
        run("limit b 85 --last-day 95")
        #expect(looked() == nil)
        let line = looked(minutes: 10 * 60)
        #expect(line?.contains("\(b) has 15% left, of which 10% may be used, which expires") == true)
    }

    // spectra-scenario: account-limits / A switch in advance / The target may not be used further
    @Test(arguments: [false, true])
    func `A switch in advance does not take a target at its limit`(inBackground: Bool) {
        run("limit b 60")
        h.used = [a: 96, b: 60, c: 5]
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + hour, interval: 60, dryRun: false)
        let outcome = inBackground ? h.subject.register(options) : SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0 }, log: { _ in }, store: h.store)
            .run(options, limits: LimitErrorSearch(folder: h.logs.folder))
        #expect(outcome.line.contains("its own limit is 60%"), "\(outcome.line)")
        #expect(h.switches.isEmpty)
    }

    @Test func `A switch in advance keeps the percentage that was named for it`() {
        run("limit a 60")
        h.used = [a: 70, b: 5, c: 5]
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: 60, dryRun: false)
        #expect(h.subject.register(options).exit == .switched)
        #expect(look(at: 70) == a && look(at: 95) == b)
    }

    @Test func `The user can name an account at its limit, and nothing is asked at once`() {
        h.set()
        h.used[b] = 70
        run("limit b 60")
        #expect(h.subject.answer(b).exit == .switched && looked() == nil)
        run("resume")
        run("rules --go-on")
        run("limit c 60")
        h.used[c] = 70
        #expect(h.subject.answer(c).line.contains("it leaves this account at 60% of its week and 98% of its 5 hours"))
    }

    // MARK: - For one week

    // spectra-scenario: account-limits / The week is over / Used up this week only
    @Test func `A limit for this week ends with the week`() {
        goOn("limit a 85")
        run("limit a 100 --this-week")
        #expect(look(at: 90) == a)
        h.resets[a] = resetOf[a]! + 7 * day
        h.clock = resetOf[a]! + hour
        #expect(look(at: 80) == a && look(at: 90) != a)
    }

    // spectra-scenario: account-limits / The week is over / An extra reset
    @Test func `An extra reset ends the week too`() {
        h.set()
        run("limit b 100 --this-week")
        run("limit b 85")
        #expect(run("show").line.contains("limit only this week, then 85%"))
        h.resets[b] = resetOf[b]! + 2 * day
        h.pass(minutes: 11)
        #expect(run("show").line.contains("40%, until 85%") && !run("show").line.contains("only this week"))
    }

    // spectra-scenario: account-limits / The reset is not known / No end of the week
    @Test func `Without a known reset only a lasting limit is possible`() {
        h.resets[b] = .some(nil)
        h.set()
        #expect(run("limit b 100 --this-week").line.contains("cswap does not say when the week of \(b) ends"))
        #expect(run("limit b 100").exit == .switched)
    }

    @Test func `Without the limit for this week the lasting one holds again`() {
        h.set()
        run("limit b 85")
        run("limit b 100 --this-week")
        #expect(run("limit b --none --this-week").exit == .switched)
        #expect(h.queue?.limits == [.init(account: h.list[1].id, name: b, always: AccountLimit(85))])
    }

    // MARK: - Skipped

    // spectra-scenario: account-limits / Skipped until the reset / Back after the reset
    @Test func `A skipped account comes back after its reset`() {
        h.resets[b] = start + 20 * hour
        h.set()
        #expect(run("skip b").line.contains("skipped, back "))
        #expect(looked() == nil && h.queue?.next(h.clock)?.id == AccountID(c))
        h.resets[b] = start + 20 * hour + 7 * day
        h.clock = start + 21 * hour
        run("show")
        #expect(h.queue?.emails == [a, c, b])
        h.used[c] = 100
        h.pass(minutes: 11)
        run("show")
        #expect(h.queue?.next(h.clock)?.id == AccountID(b))
    }

    // spectra-scenario: account-limits / The account in use / a is in use
    @Test func `The account in use cannot be skipped`() {
        h.set()
        #expect(run("skip a").line.contains("\(a) is in use; switch to another account first") && h.queue?.limits.isEmpty == true)
        #expect(run("skip d@example.com").exit == .badArguments)
        h.set([a, b])
        #expect(run("skip c").line.contains("\(c) is not in the queue"))
    }

    // spectra-scenario: account-limits / The user names it / Taken all the same
    @Test func `A skipped account can be named`() {
        h.set()
        run("skip b")
        #expect(h.subject.answer(b).exit == .switched && h.active == b)
        #expect(looked() == nil)
    }

    // spectra-scenario: account-limits / The user names it / A limit for the week it is skipped in
    @Test func `A limit for this week leaves the skip`() {
        h.set()
        run("skip b")
        #expect(run("show").line.contains("limit that an account has of its own") == false)
        run("limit b 60 --this-week")
        #expect(h.queue?.skippedUntil(h.queue!.accounts[1], h.clock) != nil && h.queue?.next(h.clock)?.id == AccountID(c))
        #expect(h.queue?.leave(h.queue!.accounts[1], h.clock).percent == 60)
    }

    @Test func `The skip can be ended`() {
        h.set()
        run("skip b")
        #expect(run("skip b").line.contains("It is skipped already."))
        #expect(run("limit b --none --this-week").exit == .switched && h.queue?.next(h.clock)?.id == AccountID(b))
        #expect(run("limit b --none --this-week").line.contains("no limit for this week, and it is not skipped"))
    }

    // MARK: - The dialog

    func ask(_ input: [String: Any], _ answer: DialogAnswer? = nil) -> ToolStep { QueueTools.change(h.subject, input: Data(jsonString(input).utf8), answer: answer) }
    func asked(_ input: [String: Any]) -> Agreement? { if case .ask(let asked) = ask(input) { asked } else { nil } }

    // spectra-scenario: account-limits / A limit in a queue that goes on / Asked for a limit, not for a skip
    @Test func `A limit in a queue that goes on needs the dialog, and a skip does not`() throws {
        goOn()
        let limit: [String: Any] = ["action": "limit", "account": b, "limitAt": 85]
        let agreement = try #require(asked(limit))
        #expect(agreement.text.contains("\(b): 85%. Before: no limit of its own") && h.queue?.limits.isEmpty == true)
        #expect(asked(["action": "skip", "account": c]) == nil && h.queue?.skippedUntil(h.queue!.accounts[2], h.clock) != nil)
        // The queue is another one since then.
        guard case .done(let output) = ask(limit, DialogAnswer(.yes, to: agreement)) else { return #expect(Bool(false)) }
        #expect(output.isError && h.queue?.limits.of(AccountID(b)) == nil)
        guard case .done = ask(limit, DialogAnswer(.yes, to: try #require(asked(limit)))) else { return #expect(Bool(false)) }
        #expect(h.queue?.limits.of(AccountID(b))?.always == AccountLimit(85))
        // Without a skip again, the account can be taken.
        #expect(asked(["action": "limit", "account": c, "noLimit": true, "onlyThisWeek": true]) != nil)
        #expect(asked(["action": "limit", "account": b, "limitAt": 60]) != nil && asked(["action": "limit", "account": b, "noLimit": true]) != nil)
    }

    // spectra-scenario: account-limits / A limit in a queue that goes on / Back to going on
    @Test func `Undo that lets the queue go on needs the dialog`() throws {
        goOn()
        run("rules --wait")
        let agreement = try #require(asked(["action": "undo"]))
        #expect(h.queue?.rules.goOnWithoutAnswer == false && !h.agent.isRegistered)
        guard case .done = ask(["action": "undo"], DialogAnswer(.yes, to: agreement)) else { return #expect(Bool(false)) }
        #expect(h.queue?.rules.goOnWithoutAnswer == true && h.agent.isRegistered)
    }

    // spectra-scenario: account-limits / A limit in a queue that goes on / A yes for another change
    @Test func `A yes to undo counts only for the change that was shown`() throws {
        goOn()
        run("stop")
        let agreement = try #require(asked(["action": "undo"]))
        run("undo")
        run("rules --leave-at 60")
        run("stop")
        guard case .done(let output) = ask(["action": "undo"], DialogAnswer(.yes, to: agreement)) else { return #expect(Bool(false)) }
        #expect(output.isError && output.texts[0].contains("nothing was changed") && h.store.read() == .none && !h.agent.isRegistered)
    }

    // spectra-scenario: account-limits / A limit in a queue that goes on / This week and after it
    @Test func `The dialog shows the lasting limit next to that of this week`() throws {
        goOn("limit b 100 --this-week")
        #expect(try #require(asked(["action": "limit", "account": b, "limitAt": 10])).text.contains("\(b): 100% this week, then 10%. Before: 100% this week, then 98%"))
        #expect(try #require(asked(["action": "limit", "account": c, "limitAt": 90, "onlyThisWeek": true])).text.contains("\(c): 90% this week, then 98%"))
    }

    @Test func `A queue that waits needs no dialog`() {
        h.set()
        for input in [["action": "limit", "account": b, "limitAt": 100], ["action": "skip", "account": c], ["action": "undo"]] as [[String: Any]] { #expect(asked(input) == nil) }
    }

    /// Claude Code shows three lines of a dialog and cuts each at the width of the window.
    @Test func `The dialog fits with limits too`() throws {
        let emails = (1...6).map { "account.number\($0)@example.com" }
        var queue = Queue(emails, inUse: emails[0], now: start)
        queue.rules.goOnWithoutAnswer = true
        queue.limits = queue.accounts.map { .init(account: $0.id, always: AccountLimit(85, lastDay: 95)) }
        let lines = try #require(QueueText.agreement(from: nil, to: queue, start)).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 3 && lines.allSatisfy { !$0.isEmpty && $0.count <= 110 } && lines[0].contains("or the limits below") && lines[0].count <= 90)
        #expect((1...6).allSatisfy { lines[1...].joined().contains("account.number\($0)") } && lines[1].contains("85/95/100%"))
    }

    // spectra-scenario: account-limits / The dialog names the change / Which account and which limit
    @Test func `The dialog says which account is meant and what is different`() throws {
        let other = "b@another.example"
        h.keys = [a, b, other]
        h.used[other] = 10
        h.resets[other] = start + 6 * day
        h.set([a, b]) { $0.rules.goOnWithoutAnswer = true }
        run("limit a 85")
        #expect(try #require(asked(["action": "limit", "account": a, "limitAt": 85, "lastHourAt": 85])).text.contains("\(a): 85/85/85%. Before: 85%"))
        #expect(try #require(asked(["action": "set", "accounts": [a, other]])).text.contains(other))
        // With a skip alone there is no limit to name.
        run("limit a --none")
        run("skip b")
        #expect(try #require(asked(["action": "add", "account": other])).text.contains("or the limits below") == false)
    }

    // spectra-scenario: account-limits / The dialog names the change / A yes after the reset
    @Test func `A yes to this week does not count for the next one`() throws {
        goOn()
        h.resets[b] = start + 600
        let input: [String: Any] = ["action": "limit", "account": b, "limitAt": 100, "onlyThisWeek": true]
        let agreement = try #require(asked(input))
        h.clock = start + 1200
        h.resets[b] = start + 600 + 7 * day
        guard case .done(let output) = ask(input, DialogAnswer(.yes, to: agreement)) else { return #expect(Bool(false)) }
        #expect(output.isError && h.queue?.limits.isEmpty == true)
    }

    // MARK: - An open question

    // spectra-scenario: account-limits / An open question / Another account instead
    @Test(arguments: ["limit b 40", "skip b", "rules --leave-at 40"])
    func `A question does not go on offering an account that may not be used`(change: String) {
        h.set()
        h.used[a] = 81
        #expect(looked()?.contains("Next is \(b)") == true)
        run(change)
        #expect(h.queue?.question == nil)
        // What was settled does not come back with it.
        #expect(h.queue?.current?.asked5h == nil)
        #expect(looked()?.contains("Next is \(c)") == true && looked() == nil)
    }

    // MARK: - Which window

    // spectra-scenario: account-limits / The 5-hour window / The text says which window
    @Test func `The texts name the percentage of each window`() {
        goOn("limit a 60")
        h.used[a] = 20
        h.five[a] = (95, start + 3 * hour)
        #expect(looked()?.contains("switches by itself at 60% of its week or 98% of its 5 hours") == true)
        h.five[a] = (90, start + 3 * hour)
        #expect(look(at: 61) == b && h.history.last?.why == "\(a) had used 61%")
    }

    // MARK: - No other account

    // spectra-scenario: account-limits / No other account is offered / Said once, and asked later
    @Test func `At its limit without another account, the user is told once`() {
        h.set()
        for line in ["limit a 60", "limit b 40", "skip c"] { run(line) }
        h.used[a] = 61
        let line = looked()
        #expect(line?.contains("\(a) has used 61% of its week, and its own limit is 60%. No other account of the queue is offered now: \(b) (at its limit of 40%), \(c) (skipped until") == true)
        #expect(line?.contains("Switch now?") == false && h.queue?.question == nil)
        h.used[a] = 70
        #expect(looked() == nil && run("show").line.contains("Next question: \(a) as soon as another account is offered"))
        run("limit b --none")
        #expect(looked()?.contains("Next is \(b)") == true)
    }

    @Test func `Without a limit of its own nothing new is said`() {
        h.set()
        run("skip b")
        run("skip c")
        h.used[a] = 98.5
        #expect(looked() == nil)
    }

    // spectra-scenario: account-limits / No other account is offered / A rate limit
    @Test func `After a rate limit no account is proposed that the user keeps back`() throws {
        h.set([a, b])
        run("skip b")
        h.used[a] = 100
        let told = try #require(h.hints.afterLimit(h.reader, h.clock))
        #expect(!told.isProposal && told.text.contains("\(b) (skipped until") && !told.text.contains("cswap switch"))
        run("limit b --none --this-week")
        h.used[b] = 100
        // Full accounts are left to cswap, as before.
        #expect(h.hints.afterLimit(h.reader, h.clock) == nil)
    }

    @Test func `The hook writes that note and no notification`() throws {
        h.set([a, b])
        run("skip b")
        h.used[a] = 100
        let store = PendingStore(root: h.data)
        #expect(StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: h.reader, store: store, queue: h.hints, now: h.clock) == "")
        #expect(try String(contentsOf: store.pendingURL("s1"), encoding: .utf8).contains("skipped until"))
    }

    @Test func `The next question names only what will be asked`() {
        h.used[b] = 60
        h.resets[a] = start + 6 * day
        h.set([a, b])
        run("limit b 60")
        #expect(!run("show").line.contains("before its reset"))
        run("limit b 60 --last-day 80")
        #expect(run("show").line.contains("\(b) 1 day before its reset"))
    }

    // MARK: - After a queue has ended

    // spectra-scenario: account-limits / The queue has ended / Shown after it
    @Test func `The limits are shown after a queue has ended`() {
        run("set a b --once")
        #expect(h.subject.answer(b).exit == .switched && h.queue?.state == .ended)
        #expect(run("limit c 85").line.contains("After:\nQueue: ended") && run("show").line.contains("Limits of single accounts, which stay: \(c) 85%."))
        #expect(h.subject.show().json.contains("85%"))
    }

    @Test func `Without a queue the week and the names are those of now`() {
        run("limit b 100 --this-week")
        h.resets[b] = resetOf[b]! + 2 * day
        #expect(!run("show").line.contains("this week"))
    }

    @Test func `A limit of an account that cswap has lost can be removed`() {
        run("limit b 85")
        h.missing = [b]
        #expect(run("limit b 60").exit == .badArguments)
        #expect(run("limit b --none").exit == .switched && (try? h.store.readLimits().get().accounts) == [])
    }

    // spectra-scenario: account-limits / The queue has ended / A limit for this week after it
    @Test func `The list of an ended queue says nothing about a new limit`() {
        run("set a b --once")
        #expect(h.subject.answer(b).exit == .switched && h.queue?.state == .ended)
        h.clock = start + 20 * day
        for id in [a, b, c] { h.resets[id] = h.clock + 3 * day }
        h.keys = [c, a, b]
        run("limit 1 60 --this-week")
        #expect((try? h.store.readLimits().get().accounts)?.map(\.account.stored) == [c])
        run("set a b c")
        let line = run("show").line
        #expect(line.contains("until 60%\n") && line.contains("used up from \(QueueText.time(h.clock + 3 * day - hour, now: h.clock)), limit only this week"), "\(line)")
    }

    @Test func `An ended limit for a week does not count any more`() throws {
        goOn("limit b 60 --this-week")
        h.resets[b] = resetOf[b]! + 7 * day
        h.resets[a] = start + 9 * day
        h.clock = resetOf[b]! + hour
        let line = run("show").line
        #expect(!line.contains("limit of its own") && !line.contains("60%"))
        #expect(try String(contentsOf: h.store.file, encoding: .utf8).contains("\"format\" : 1"))
    }

    @Test func `What is not in the line of an account is said another way`() {
        h.used[b] = .some(nil)
        h.set([a, b])
        #expect(run("limit c 85").line.contains("Limits of accounts outside the queue: \(c) 85%."))
        #expect(run("skip b").line.contains("skipped, back "))
        #expect(run("stop").line.contains("\(b) skipped until"))
    }

    @Test func `Without a queue two accounts with one address are told apart`() {
        h.shareOneEmail()
        run("limit 1 60")
        run("limit 3 90")
        let line = run("show").line
        #expect(line.contains("\(a) (Max 20x) 60%") && line.contains("\(a) (Team) 90%"))
    }

    // MARK: - The file

    // spectra-scenario: account-limits / The queue ends / Kept over a stop
    @Test func `The limits stay when the queue ends`() throws {
        h.set()
        run("limit a 85")
        let mode = try FileManager.default.attributesOfItem(atPath: h.store.limitsFile.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(run("stop").line.contains("No queue.\nLimits of single accounts, which stay: \(a) 85%."))
        #expect(run("show").line.contains("\(a) 85%"))
        run("set a b c")
        #expect(h.queue?.limits.of(AccountID(a))?.always == AccountLimit(85) && run("show").line.contains("50%, until 85%"))
    }

    @Test func `A dry run of a limit stores nothing`() {
        let outcome = run("limit a 85 --dry-run")
        #expect(outcome.exit == .switched && outcome.line.contains("\(a) 85%") && outcome.line.contains("nothing is stored"))
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
    }

    // spectra-scenario: account-limits / A broken file / Set aside
    @Test func `A broken file of limits stops the queue until the user stops it`() throws {
        goOn("limit a 60")
        let half = try Data(contentsOf: h.store.limitsFile).prefix(40), queue = try Data(contentsOf: h.store.file)
        try half.write(to: h.store.limitsFile)
        #expect(look(at: 99) == a && h.subject.answer(b).exit == .cannotRead && run("show").line.contains("limits.json is damaged"))
        #expect(try Data(contentsOf: h.store.limitsFile) == half && Data(contentsOf: h.store.file) == queue)
        #expect(run("stop").exit == .switched)
        let aside = try #require(FileManager.default.contentsOfDirectory(at: h.store.folder, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("limits-unreadable-") })
        #expect(try Data(contentsOf: aside) == half && h.store.read() == .none && h.switches.isEmpty)
        #expect(run("set a b c").exit == .switched)
    }

    @Test func `A switch in advance is not made while the limits cannot be read`() throws {
        run("limit b 60")
        try Data("{".utf8).write(to: h.store.limitsFile)
        h.used = [a: 96, b: 60, c: 5]
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + hour, interval: 60, dryRun: false)
        let outcome = SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0 }, log: { _ in }, store: h.store)
            .run(options, limits: LimitErrorSearch(folder: h.logs.folder))
        #expect(outcome.exit == .cannotRead && h.switches.isEmpty)
    }

    // spectra-scenario: account-limits / A version without limits / Format 2 and back
    @Test func `A queue with limits has a newer format`() throws {
        func format() throws -> Int? { (try JSONSerialization.jsonObject(with: Data(contentsOf: h.store.file)) as? [String: Any])?["format"] as? Int }
        h.set()
        #expect(try format() == 1)
        run("limit b 85")
        #expect(try format() == 2)
        run("limit b --none")
        #expect(try format() == 1)
        #expect(try !String(contentsOf: h.store.file, encoding: .utf8).contains("limits\""))
    }

    // spectra-scenario: account-limits / A version without limits / Its own time of the next look
    @Test func `A version without limits cannot take the next look away`() {
        h.set()
        #expect(FileManager.default.fileExists(atPath: h.store.nextLook.path))
        run("limit b 85")
        #expect(!FileManager.default.fileExists(atPath: h.store.nextLook.path) && FileManager.default.fileExists(atPath: h.store.nextLookWithLimits.path))
        h.used[a] = 81
        #expect(looked() != nil)
        run("limit b --none")
        #expect(FileManager.default.fileExists(atPath: h.store.nextLook.path) && !FileManager.default.fileExists(atPath: h.store.nextLookWithLimits.path))
    }

    // spectra-scenario: account-limits / A version without limits / A switch in advance stays readable
    @Test func `A switch in advance keeps the old format`() throws {
        run("limit b 90")
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: 60, dryRun: false)).exit == .switched)
        #expect(try String(contentsOf: h.store.file, encoding: .utf8).contains("\"format\" : 1"))
    }

    // spectra-scenario: account-limits / A broken file / A switch in advance can be cancelled
    @Test func `A switch in advance can be cancelled without the limits`() throws {
        run("limit c 85")
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: 60, dryRun: false)).exit == .switched)
        let good = try Data(contentsOf: h.store.limitsFile)
        try Data("{".utf8).write(to: h.store.limitsFile)
        #expect(h.subject.status().contains("Nothing is switched now, because") && h.subject.status().contains("registered"))
        #expect(h.subject.cancel().line.contains("cancelled"))
        try good.write(to: h.store.limitsFile)
        h.subject.refreshAgent()
        #expect(!h.agent.isRegistered && look(at: 97) == a)
    }

    // spectra-scenario: account-limits / A broken file / launchd does not answer
    @Test func `Stopping with a broken file never leaves a queue without its limits`() throws {
        goOn("limit a 85")
        try Data("{".utf8).write(to: h.store.limitsFile)
        h.launchctl.bootoutWorks = false
        #expect(run("stop").exit == .agentFailed)
        #expect(h.store.read() == .none && look(at: 99) == a)
    }

    // spectra-scenario: account-limits / What undo needs cannot be written / Stop and pause all the same
    @Test(arguments: ["stop", "pause"])
    func `Stop and pause do not depend on undo`(change: String) throws {
        goOn("limit a 85")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: h.store.limitsFile.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: h.store.limitsFile.path) }
        let outcome = run(change)
        #expect(outcome.exit == .switched && outcome.line.contains("`queue undo` cannot take this back"))
        #expect(look(at: 99) == a)
        #expect(run("limit a 90").exit == .agentFailed)
    }

    // spectra-scenario: account-limits / A version without limits / Its background job
    @Test func `The job of an older version is replaced for a switch in advance too`() throws {
        h.program = "/data/versions/0.8.0/cswap-connector"
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: 60, dryRun: false)).exit == .switched)
        h.program = "/data/versions/0.9.0/cswap-connector"
        run("limit b 45")
        #expect(try String(contentsOf: h.agent.plistURL, encoding: .utf8).contains("/data/versions/0.9.0/"))
        h.used[b] = 46
        #expect(look(at: 96) == a && h.switches.isEmpty)
    }

    @Test func `A lost job is said`() {
        goOn("limit b 85")
        #expect(!run("show").line.contains("LaunchAgent is missing"))
        #expect(h.agent.remove())
        #expect(run("show").line.contains("LaunchAgent is missing"))
    }

    /// An older version has set the queue and its job.
    @Test func `The job of an older version is replaced as soon as the queue has limits`() throws {
        run("limit b 85")
        h.program = "/data/versions/0.8.0/cswap-connector"
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(h.agent.register() == nil)
        // As the older version writes it.
        let text = try String(contentsOf: h.store.file, encoding: .utf8).replacingOccurrences(of: "\"format\" : 2", with: "\"format\" : 1")
        try text.write(to: h.store.file, atomically: true, encoding: .utf8)
        h.program = "/data/versions/0.9.0/cswap-connector"
        h.used[a] = 81
        _ = looked()
        #expect(try String(contentsOf: h.agent.plistURL, encoding: .utf8).contains("/data/versions/0.9.0/"))
    }

    @Test func `A terminal switch waits while the limits cannot be read`() throws {
        run("limit b 60")
        h.used = [a: 50, b: 60, c: 5]
        let store = h.store
        let outcome = SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0; h.used[a] = 96; try? Data("{".utf8).write(to: store.limitsFile) },
                               log: { _ in }, store: store).run(SwitchAtOptions(from: a, to: b, at: 95, until: start + hour, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: h.logs.folder))
        #expect(h.switches.isEmpty && outcome.exit == .untilPassed)
    }

    /// An older program would take its job away when it cannot read the queue.
    @Test func `The background look gets the program that knows limits`() throws {
        h.program = "/data/versions/0.8.0/cswap-connector"
        h.set()
        run("rules --go-on")
        h.program = "/data/versions/0.9.0/cswap-connector"
        run("limit b 85")
        #expect(try String(contentsOf: h.agent.plistURL, encoding: .utf8).contains("/data/versions/0.9.0/"))
    }

    // MARK: - What is shown

    // spectra-scenario: account-limits / A queue with limits / Now and later
    @Test func `The limit of each account is shown`() throws {
        h.set()
        run("limit b 85 --last-day 95")
        run("skip c")
        let (text, json) = h.subject.show()
        let lines = text.split(separator: "\n").map(String.init), rise = resetOf[b]! - day
        #expect(text.contains("95% from \(QueueText.time(rise, now: h.clock)),"))
        #expect(lines.contains { $0.contains(b) && $0.hasSuffix("40%, until 85%") })
        #expect(lines.contains { $0.contains(c) && $0.contains("skipped, back \(QueueText.time(resetOf[c]!, now: h.clock)) at the end") })
        let accounts = try #require((JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])?["accounts"] as? [[String: Any]])
        let limit = try #require(accounts[1]["limit"] as? [String: Any])
        #expect(limit["now"] as? Double == 85 && limit["risesTo"] as? Double == 95 && limit["risesAt"] as? String == SwitchAt.timestamp(rise) && limit["mayStillBeUsed"] as? Double == 45)
        #expect(accounts[2]["skippedUntil"] as? String == SwitchAt.timestamp(resetOf[c]!) && accounts[0]["limit"] is NSNull)
    }
}
