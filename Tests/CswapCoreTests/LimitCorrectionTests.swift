import Foundation
import Testing
@testable import CswapCore

private let hour: TimeInterval = 3600, day: TimeInterval = 86400

/// Cases at the edges of limits, `skip` and `undo`: a stop in between, a reset in between, or another state of the queue.
struct LimitCorrectionTests {
    let h = QueueHarness()

    @discardableResult
    func run(_ line: String) -> SwitchAtOutcome {
        h.subject.run(line.split(separator: " ").map { ["a": a, "b": b, "c": c][String($0)] ?? String($0) })
    }

    func looked() -> String? {
        h.pass(minutes: 11)
        return h.breakLine()
    }

    func register(until: Date = start + day) -> SwitchAtOutcome {
        h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: until, interval: 60, dryRun: false))
    }

    func limits() throws -> [AccountLimits.Entry] { try h.store.readLimits().get().accounts }

    // MARK: - After a rate limit

    /// What Claude reads before the next prompt after a rate limit, and whether there was a notification.
    func proposal(_ number: Int) -> (text: String, isNotified: Bool) {
        h.proposes = number
        let store = PendingStore(root: h.data.appendingPathComponent(UUID().uuidString))
        let output = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: h.reader, store: store, queue: h.hints, now: h.clock)
        return (PendingHintHook.handle(sessionID: "s1", prompt: "hello", store: store, now: h.clock), !output.isEmpty)
    }

    // spectra-scenario: account-limits / No other account is offered / A rate limit while the queue does not run
    @Test(arguments: ["pause", "by hand", "stop"])
    func `cswap's own choice is not proposed when the user keeps it back`(state: String) {
        h.set()
        run("skip b")
        run("limit c 60")
        if state == "by hand" { h.active = c; h.used[c] = 100 } else { run(state) }
        let told = proposal(2)
        #expect(told.text.contains("\(b)") && told.text.contains("skipped until") && !told.text.contains("cswap switch 2") && !told.isNotified, "\(told)")
        #expect(told.text.contains("the queue is paused") == (state != "stop"))
        // One that may be used is proposed as before.
        if state != "by hand" { #expect(proposal(3).text.contains("cswap switch 3") && proposal(3).isNotified) }
        h.used[c] = 60
        if state != "by hand" { #expect(proposal(3).text.contains("at its limit of 60%")) }
    }

    @Test func `Without the account list nothing is proposed that the user may keep back`() {
        h.set()
        run("skip b")
        run("limit c 100")
        run("pause")
        h.readable = false
        #expect(proposal(2).text.contains("cswap cannot be read now") && !proposal(2).text.contains("cswap switch 2"))
        // Used up is no reason to keep one back.
        #expect(proposal(3).text.contains("cswap switch 3"))
        h.readable = true
        try? Data("{".utf8).write(to: h.store.limitsFile)
        #expect(proposal(3).text.contains("is damaged") && !proposal(3).text.contains("cswap switch 3"))
    }

    @Test func `Without the account list the lasting limit counts too`() {
        h.set()
        run("limit b 60")
        run("limit b 100 --this-week")
        run("pause")
        h.readable = false
        #expect(proposal(2).text.contains("cswap cannot be read now"))
    }

    @Test func `A skip that has ended stays ended while cswap reports no reset`() {
        h.set()
        run("skip b")
        run("pause")
        h.resets[b] = resetOf[b]! + 2 * day
        h.pass(minutes: 11)
        run("show")
        h.resets[b] = .some(nil)
        #expect(proposal(2).text.contains("cswap switch 2"))
    }

    @Test(arguments: [(92.0, 10.0), (55, 100)])
    func `The reason is what the user has set`(used: Double, five: Double) {
        h.set()
        run("limit b 60")
        run("pause")
        h.used[b] = used
        h.five[b] = (five, start + 3 * hour)
        #expect(proposal(2).text.contains(used > 60 ? "keeps it back (at its limit of 60%)" : "keeps it back (less than 10% may still be used, up to its limit of 60%)"))
    }

    // MARK: - Naming an account

    // spectra-scenario: account-limits / No other account is offered / Only what can be named
    @Test func `Only an account that queue switch takes can be named`() {
        h.set()
        for line in ["limit a 60", "limit b 40", "skip c"] { run(line) }
        h.used[a] = 61
        #expect(looked()?.hasSuffix("It stays in use. You can name \(b) or \(c) all the same, or change a limit.") == true)
        // A queue that goes on would leave b again by itself.
        run("rules --go-on")
        #expect(h.hints.afterLimit(h.reader, h.clock)?.text.contains("If they name \(c) all the same") == true)
        #expect(h.subject.answer(b).exit == .targetUnavailable)
        h.used[c] = 100
        #expect(h.hints.afterLimit(h.reader, h.clock)?.text.contains("all the same") == false)
        #expect(h.subject.answer(c).exit == .targetUnavailable && h.switches.isEmpty)
        run("limit a 61")
        #expect(looked()?.hasSuffix("It stays in use. You can change a limit.") == true)
    }

    // MARK: - The background job

    // spectra-scenario: account-limits / A version without limits / The job leaves itself alone
    @Test func `A look of launchd never takes its own job away`() {
        h.set { $0.rules.goOnWithoutAnswer = true }
        run("limit b 85")
        #expect(h.agent.isRegistered)
        h.program = "/data/versions/0.9.0/cswap-connector"
        let before = h.launchctl.changes.count
        h.used[a] = 99
        #expect(!h.subject.step() && h.active == b)
        #expect(h.launchctl.changes.count == before && h.agent.isRegistered)
        // The next session start does it.
        h.subject.refreshAgent()
        #expect(h.launchctl.changes.count > before)
    }

    // spectra-scenario: switch-at / Registered in the background / Due at once, with a limit
    @Test func `A switch that is made at once leaves no job, also with a limit`() {
        run("limit b 90")
        h.used[a] = 96
        #expect(register().line.hasPrefix("ended at once: switched: "))
        #expect(!h.agent.isRegistered && !h.launchctl.loaded)
    }

    @Test func `A switch that cannot be stored leaves no job, also with a limit`() {
        run("limit b 90")
        _ = register()
        _ = h.subject.cancel()
        #expect(chmod(h.store.folder.path, 0o500) == 0)
        defer { chmod(h.store.folder.path, 0o700) }
        #expect(register().line.contains("cannot be stored") && !h.agent.isRegistered && !h.launchctl.loaded)
    }

    // spectra-scenario: account-queue / The LaunchAgent is gone / Paused and resumed
    @Test func `A paused queue does not wait for its job`() {
        h.set { $0.rules.goOnWithoutAnswer = true }
        run("pause")
        #expect(h.agent.remove())
        #expect(!run("show").line.contains("LaunchAgent is missing"))
        run("resume")
        #expect(h.agent.isRegistered && h.agent.remove() && run("show").line.contains("LaunchAgent is missing"))
    }

    // MARK: - The last change and a switch in advance

    // spectra-scenario: account-limits / It cannot be taken back / A switch in advance that was made at once
    @Test func `A switch that is made at once is the last change too`() {
        run("set a b c")
        run("stop")
        h.used[a] = 96
        #expect(register().line.hasPrefix("ended at once: "))
        #expect(run("undo").line.contains("there is no change to take back") && h.queue?.isSingleSwitch == true)
    }

    // spectra-scenario: account-limits / The queue was stopped / A switch in advance that was not made
    @Test(arguments: ["by hand", "full"])
    func `A switch that ends without being made changes nothing`(why: String) {
        run("set a b c")
        run("stop")
        if why == "full" { h.used = [a: 96, b: 100, c: 5] } else { h.active = c }
        #expect(register().line.hasPrefix("ended at once: not switched"))
        h.active = a
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, b, c] && h.switches.isEmpty)
    }

    // spectra-scenario: account-limits / What undo needs cannot be written / A switch in advance that cannot note it
    @Test(arguments: [50.0, 96])
    func `It is said when the queue from before could still come back`(used: Double) throws {
        run("set a b c")
        run("stop")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: h.store.limitsFile.path)
        defer { try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: h.store.limitsFile.path) }
        h.used[a] = used
        let outcome = register()
        #expect(outcome.exit == .switched && outcome.line.contains("`queue undo` can still bring back what was there before"), "\(outcome.line)")
    }

    // spectra-scenario: account-limits / The queue was stopped / launchd refused a switch in advance
    @Test func `The last change stays when launchd refuses the switch`() {
        run("set a b c")
        run("stop")
        h.launchctl.bootstrapExit = 5
        #expect(register().exit == .agentFailed)
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, b, c])
    }

    // MARK: - A yes for one week

    func week(_ reset: Date) throws -> Agreement {
        h.resets[b] = reset
        guard case .ask(let asked) = QueueTools.change(h.subject, input: Data(thisWeek.utf8)) else { throw CommandFailure.notFound }
        return asked
    }

    var thisWeek: String {
        jsonString(["action": "limit", "account": b, "limitAt": 100, "onlyThisWeek": true])
    }

    func isTaken(_ asked: Agreement, _ reset: Date) -> Bool {
        h.resets[b] = reset
        guard case .done(let output) = QueueTools.change(h.subject, input: Data(thisWeek.utf8), answer: DialogAnswer(.yes, to: asked)) else { return false }
        return !output.isError
    }

    /// The next Monday 00:00 UTC, where the number of the week changes.
    let monday = Date(timeIntervalSinceReferenceDate: ((start.timeIntervalSinceReferenceDate / Queue.week).rounded(.down) + 1) * Queue.week)

    // spectra-scenario: account-limits / The dialog names the change / A yes, and the reset moves
    @Test func `A yes counts for the reset that was shown, within an hour`() throws {
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(!isTaken(try week(monday - 3 * day), monday - day))
        #expect(isTaken(try week(monday - 1), monday + 1))
    }

    // MARK: - Undo

    // spectra-scenario: account-limits / An order is taken back / A stop between the two files
    @Test(arguments: ["remove c", "add c", "pause"])
    func `A change that never reached the queue leaves its order`(change: String) throws {
        run(change == "add c" ? "set a b" : "set a c b")
        run("rules --ask-at 70")
        let queue = try Data(contentsOf: h.store.file), before = h.queue
        run(change)
        try queue.write(to: h.store.file)
        #expect(run("undo").exit == .switched)
        #expect(h.queue?.emails == before?.emails && h.queue?.state == .running && h.queue?.rules == before?.rules)
    }

    // spectra-scenario: account-limits / The queue was stopped / The report of its end
    @Test func `The report of a stopped queue goes, also after a reset`() {
        h.resets[b] = start + hour
        run("set a b c --once")
        run("stop")
        #expect(h.reports.hasCurrent)
        h.resets[b] = start + hour + Queue.week
        h.clock = start + 2 * hour
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, c, b] && !h.reports.hasCurrent)
    }

    // spectra-scenario: account-limits / A limit is taken back / The same limit again
    @Test func `A limit that is there already is no change`() throws {
        run("limit a 85")
        run("limit b 60")
        run("limit a 85")
        #expect(run("undo").exit == .switched)
        #expect(try limits().map(\.account.email) == [a])
    }

    @Test func `A limit that has ended is no change`() throws {
        run("limit b 85")
        run("limit b 100 --this-week")
        run("limit c 60")
        h.resets[b] = resetOf[b]! + 2 * day
        run("limit b 85")
        #expect(run("undo").exit == .switched)
        #expect(try limits().map(\.account.email) == [b] && limits().current(h.list, nil, h.clock)[0].week == nil)
    }

    // spectra-scenario: account-limits / Skipped until the reset / A wrong reset for a moment
    @Test func `A reset that is wrong for a moment does not end a skip`() throws {
        h.set { $0.rules.goOnWithoutAnswer = true }
        run("skip b")
        h.resets[b] = resetOf[b]! + 2 * hour
        run("rules --ask-at 70")
        h.resets[b] = resetOf[b]!
        h.pass(minutes: 11)
        h.used[a] = 99
        h.subject.runStep()
        #expect(h.active == c)
    }

    @Test func `Undo of a skip holds also when the reset is wrong for a moment`() {
        h.set()
        run("skip b")
        h.resets[b] = resetOf[b]! + 2 * hour
        #expect(run("undo").exit == .switched)
        h.resets[b] = resetOf[b]!
        h.pass(minutes: 11)
        #expect(!run("show").line.contains("skipped until"))
    }

    @Test(arguments: ["pause", "limit c 60", "rules --ask-at 70"])
    func `The end of a week is not part of the next change`(again: String) {
        run("set a b c")
        run("limit b 100 --this-week")
        run(again)
        h.clock = resetOf[b]! + hour
        for id in [a, b] { h.resets[id] = resetOf[id]! + Queue.week }
        run(again)
        #expect(run("undo").exit == .switched)
        #expect(h.queue?.state == .running && h.queue?.rules.askAt == 80 && h.queue?.limits.of(AccountID(c)) == nil)
    }

    @Test(arguments: ["limit b 100 --this-week", "limit b 85", "skip b"])
    func `The same again is no change, also when the reset moves by a second`(change: String) {
        run("set a b c")
        run("limit c 60")
        run(change)
        h.resets[b] = resetOf[b]! + 1
        h.aliases = [b: "work"]
        run(change)
        #expect(run("undo").exit == .switched && h.queue?.limits.map(\.account.email) == [c])
    }

    @Test func `The report is found in another time zone too`() {
        let report = "\(EndReports.heading) the queue ended at 2026-12-28T10:00:00+09:00: cancelled"
        h.reports.add(report)
        h.reports.takeBack(endedAt: AccountsBlock.parseDate("2026-12-28T09:00:01+08:00")!)
        #expect(h.reports.hasCurrent)
        h.reports.takeBack(endedAt: AccountsBlock.parseDate("2026-12-28T09:00:00+08:00")!)
        #expect(!h.reports.hasCurrent)
    }

    // MARK: - Asked and told again

    // spectra-scenario: account-limits / An open question / Stored by version 0.8.0
    @Test func `A question of an older version is asked again`() {
        h.set()
        h.used[a] = 81
        #expect(looked()?.contains("Next is \(b)") == true)
        h.store.save({ var queue = h.queue!; queue.question?.about = nil; return queue }())
        run("skip b")
        #expect(h.queue?.question == nil && looked()?.contains("Next is \(c)") == true && looked() == nil)
    }

    // spectra-scenario: account-limits / No other account is offered / Raised and lowered again
    @Test func `The user is told again after the limit was another one`() {
        h.set()
        for line in ["limit a 60", "limit b 40", "skip c"] { run(line) }
        h.used[a] = 61
        #expect(looked()?.contains("its own limit is 60%") == true && looked() == nil)
        run("limit c 70")
        #expect(looked() == nil)
        run("limit a 85")
        run("limit a 60")
        #expect(looked()?.contains("its own limit is 60%") == true && looked() == nil)
    }

    @Test func `The user is told again although another account was in use when the limit changed`() {
        h.set()
        for line in ["limit a 60", "limit b 40", "skip c"] { run(line) }
        h.used[a] = 61
        #expect(looked()?.contains("its own limit is 60%") == true)
        #expect(h.subject.answer(c).exit == .switched)
        run("limit a 85")
        run("limit a 60")
        h.pass(minutes: 11)
        #expect(h.subject.answer(a).exit == .switched)
        #expect(looked()?.contains("its own limit is 60%") == true && looked() == nil)
    }

    // MARK: - What is shown

    // spectra-scenario: account-limits / The week is over / Not shown any more
    @Test(arguments: ["limit c 60 --this-week", "limit c 60 --this-week --last-day 70"])
    func `A limit outside the queue ends with an extra reset`(limit: String) {
        h.set([a, b])
        run(limit)
        #expect(run("show").line.contains("this week"))
        h.resets[c] = resetOf[c]! + 2 * day
        h.pass(minutes: 11)
        #expect(!run("show").line.contains("this week"))
        #expect(!run("pause").line.contains("this week") && !run("stop").line.contains("this week"))
    }

    // spectra-scenario: account-limits / An ended queue is shown / After a switch by hand
    @Test func `The lines of an ended queue have no limits`() throws {
        run("set a b c --once")
        run("limit a 60 --this-week")
        run("skip b")
        h.active = c
        h.pass(minutes: 11)
        #expect(run("show").line.contains("Queue: ended") && h.queue?.emails.count == 3)
        for id in [a, b] { h.resets[id] = resetOf[id]! + 2 * day }
        let (text, json) = h.subject.show()
        #expect(!text.contains("this week") && !text.contains("skipped until") && !text.contains("<- next"), "\(text)")
        #expect(!json.contains("\"onlyThisWeek\":true") && json.contains("\"next\":null"))
    }

    // spectra-scenario: account-limits / The dialog names the change / Many limits that stay
    @Test func `The limits that stay fit into their line`() throws {
        let emails = (1...8).map { "account.number\($0)@example.com" }
        var before = Queue(emails, inUse: emails[0], now: start)
        before.rules.goOnWithoutAnswer = true
        before.limits = before.accounts.dropFirst().map { .init(account: $0.id, always: AccountLimit(85, lastDay: 95)) }
        var after = before
        after.limits.append(.init(account: after.accounts[0].id, always: AccountLimit(60)))
        let lines = try #require(QueueText.agreement(from: before, to: after, start)).split(separator: "\n")
        #expect(lines.count == 3 && lines.allSatisfy { $0.count <= 110 } && lines[2] == "The limits of 7 other accounts stay. This holds until you change it.")
        before.limits = Array(before.limits.prefix(2))
        after.limits = before.limits + after.limits.suffix(1)
        #expect(try #require(QueueText.agreement(from: before, to: after, start)).contains("The rest stays: account.number2 85/95/100%, account.number3 85/95/100%."))
    }

    // MARK: - Accounts that cswap has lost

    // spectra-scenario: account-limits / cswap has lost an account / Two lost accounts with one address
    @Test func `Of two lost accounts with one address, the user says which one`() throws {
        h.shareOneEmail()
        run("limit 1 60")
        run("limit 3 90")
        h.active = b
        h.missing = [aHome, aTeam]
        let outcome = run("limit a --none")
        #expect(outcome.exit == .badArguments && outcome.line.contains("'\(a) (Max 20x)'") && outcome.line.contains("'\(a) (Team)'"), "\(outcome.line)")
        #expect(try limits().count == 2)
        #expect(h.subject.run(["limit", "\(a) (Team)", "--none"]).exit == .switched)
        #expect(try limits().map(\.account.stored) == [aHome])
        #expect(run("limit a --none").exit == .switched)
        #expect(try limits().isEmpty)
    }

    @Test func `A lost account whose limit has ended is not one of them`() throws {
        h.shareOneEmail()
        run("limit 1 60 --this-week")
        run("limit 3 90")
        h.active = b
        h.missing = [aHome, aTeam]
        h.clock = resetOf[a]! + hour
        #expect(run("limit a --none").exit == .switched)
        #expect(try limits().current([], nil, h.clock).isEmpty)
    }

    /// Both were alone in cswap when they got their limit, so they had the same name.
    @Test func `Two lost accounts with one name are told apart by what is stored`() throws {
        h.keys = [aHome, b]
        h.active = b
        run("limit 1 60")
        h.keys = [b, aTeam]
        run("limit 2 90")
        h.keys = [b]
        let outcome = run("limit a --none")
        #expect(outcome.line.contains("'\(aHome)'") && outcome.line.contains("'\(aTeam)'"), "\(outcome.line)")
        #expect(h.subject.run(["limit", aTeam, "--none"]).exit == .switched)
        #expect(try limits().map(\.account.stored) == [aHome])
    }
}
