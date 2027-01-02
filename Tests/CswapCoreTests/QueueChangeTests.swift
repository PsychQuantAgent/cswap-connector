import Foundation
import Testing
@testable import CswapCore

/// The `queue` command.
struct QueueChangeTests {
    let h = QueueHarness()

    @discardableResult
    func run(_ line: String) -> SwitchAtOutcome {
        h.subject.run(line.split(separator: " ").map { ["a": a, "b": b, "c": c][String($0)] ?? String($0) })
    }

    // spectra-scenario: account-queue / One account is added / Placed by its reset
    @Test func `An account without a place goes where its reset puts it`() {
        run("set a c")
        let outcome = run("add b")
        #expect(outcome.exit == .switched)
        #expect(h.queue?.emails == [a, b, c])
        #expect(outcome.line.contains("Before:") && outcome.line.contains("After:"))
    }

    // spectra-scenario: account-queue / Two accounts reset together / Both are named
    @Test func `Accounts that reset together are named`() {
        h.resets[c] = resetOf[b]! + 1200
        #expect(run("set a b c").line.contains("\(b) and \(c) reset at about the same time"))
    }

    // spectra-scenario: account-queue / The new order after an extra reset / The proposed order is set
    @Test func `Setting the proposed order ends the proposal`() {
        run("set a b c")
        run("limit --default 90")
        h.resets[c] = start + 86400
        h.pass(minutes: 11)
        _ = h.breakLine()
        #expect(h.queue?.newOrder != nil)
        #expect(run("set c a b").exit == .switched)
        #expect(h.queue?.emails == [c, a, b])
        #expect(h.queue?.newOrder == nil && h.queue?.rules.leaveAt == 90)
        #expect(h.breakLine() == nil)
    }

    // spectra-scenario: account-queue / A dry run / Nothing is written
    @Test func `A dry run stores nothing`() {
        let outcome = run("set a b --dry-run")
        #expect(outcome.exit == .switched && outcome.line.contains("1 \(a)") && outcome.line.contains("nothing is stored"))
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
        run("set a b c")
        let before = h.queue
        for line in ["set b a --dry-run", "remove c --dry-run", "move c 1 --dry-run", "limit --default 60 --dry-run", "remind a 80 --dry-run"] { #expect(run(line).exit == .switched, "\(line)") }
        #expect(h.queue == before)
    }

    // spectra-scenario: account-queue / cswap does not answer / The stored usage with its time
    @Test func `Without cswap the stored usage is shown with its time`() {
        run("set a b")
        let read = QueueText.format(start, "HH:mm")
        h.pass(minutes: 6)
        h.readable = false
        let outcome = run("show")
        #expect(outcome.exit == .switched)
        #expect(outcome.line.contains("In use  > 1 \(a)   ██████████░░░░░░░░░┊  50%, until 98%") && outcome.line.contains("2 \(b)   ████████░░░░░░░░░░░┊  40%") && outcome.line.contains("Default limit: 98%") && outcome.line.contains("Reminders: none."))
        #expect(outcome.line.contains("Usage as of \(read); it cannot be read now: cswap did not answer"))
        #expect(outcome.line.contains("\nNext      2 \(b)"))
    }

    @Test func `Stored usage from before a reset is not shown as if it were current`() {
        h.resets[b] = start + 2 * 3600
        run("set b a")
        h.readable = false
        h.pass(minutes: 3 * 60)
        let line = run("show").line
        #expect(line.contains("2 \(b)   has reset since then") && !line.contains("40%") && !line.contains("Next ("))
        h.pass(minutes: 30 * 60)
        #expect(run("show").line.contains("Usage as of \(QueueText.time(start, now: h.clock));"))
    }

    // spectra-scenario: account-queue / No queue / How to begin
    @Test func `Without a queue it says how to set one`() {
        let outcome = run("show")
        #expect(outcome.exit == .switched && outcome.line.contains("`queue set"))
        #expect(h.reads == 0)
        for line in ["add b", "pause", "resume", "stop", "limit --default 60"] { #expect(run(line).exit == .badArguments, "\(line)") }
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
    }

    @Test func `What is shown`() {
        run("set a b c")
        run("remind b 90 80 --before-reset")
        run("switch b")
        h.used[b] = 85
        h.pass(minutes: 11)
        _ = h.breakLine()
        h.pass(minutes: 1)
        let text = run("show").line
        #expect(text.hasPrefix("Queue: running, switches by itself. Usage as of "))
        #expect(text.contains("\nIn use (2nd)  > 2 \(b)   █████████████████░░┊  85%, until 98%\n"))
        #expect(text.contains("\nNext (1st)      1 \(a)   ") && text.contains("resets \(QueueText.time(resetOf[a]!, now: h.clock))"))
        #expect(text.contains("\nDefault limit: 98%, for an account without a limit of its own.\nReminders: \(b) at 80% and 90%, and before its quota expires.") && !text.contains("uestion"))
        #expect(text.contains("Last switches: ") && text.contains("\(a) -> \(b)"))
        #expect(!text.contains("Resting"))
    }

    // spectra-scenario: account-queue / The place is not the number / Account 3 comes first
    @Test func `The number for a command is shown beside the place`() {
        run("set c a b")
        let text = run("show").line
        #expect(text.contains("\nNext (1st)      3 \(c)   ") && text.contains("\nIn use (2nd)  > 1 \(a)   ") && text.contains("\n3rd             2 \(b)   "), "\(text)")
        run("stop")
        h.shareOneEmail(teamPlan: "Max 20x")
        run("set 3 1 2")
        let same = run("show").line
        #expect(same.contains("\nNext (1st)        a (account 3)   "), "\(same)")
        #expect(same.components(separatedBy: "account 3").count == 2 && same.contains("  2 b "), "\(same)")
    }

    // spectra-scenario: account-queue / Read a moment ago / Four minutes and six
    @Test func `Usage of the last five minutes is not read again`() {
        run("set a b")
        h.pass(minutes: 4)
        run("show")
        #expect(h.reads == 1)
        h.pass(minutes: 2)
        run("show")
        #expect(h.reads == 2)
    }

    @Test func `Adding, moving and removing`() {
        run("set a b")
        #expect(run("add c --at 1").exit == .switched)
        #expect(h.queue?.emails == [c, a, b])
        run("move c 3")
        #expect(h.queue?.emails == [a, b, c])
        run("remove b")
        #expect(h.queue?.emails == [a, c])
    }

    // spectra-scenario: account-reminders / A percentage is reached / Once a week, whatever happens to the queue
    @Test(arguments: ["stop", "remove", "undo", "before the queue"])
    func `A reminder does not come twice because the queue or the account was away`(case: String) {
        h.used[a] = 85
        h.resets[b] = start + 20 * 3600
        func change(_ change: QueueChange) { #expect(h.subject.change(change).exit == .switched, "\(change)") }
        h.remind(a, [80])
        if `case` != "before the queue" {
            h.set()
            h.remind(b, [], beforeReset: true)
            #expect(h.breakLine()?.contains("\(b) has ") == true)
            h.pass(minutes: 11)
        }
        switch `case` {
        case "stop": change(.stop); change(.set([a, b, c], once: false))
        case "remove": change(.remove(b)); change(.add(b, place: nil))
        case "undo": change(.remind(b, nil)); change(.undo)
        default: change(.set([a, b, c], once: false))
        }
        #expect(h.breakLine() == nil)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
    }

    @Test func `A reminder that cannot come says so`() {
        h.set()
        #expect(run("remind a 80 99").line.contains("A reminder at 98% or more comes only while the limit of \(a) is higher, because the queue leaves it at 98%."))
        #expect(!run("remind a 80").line.contains("comes only while"))
        run("limit a 85 --last-day 95")
        h.resets[a] = start + 20 * 3600
        #expect(run("remind a 90").line.contains("A reminder at 85% or more comes only while"))
    }

    // spectra-scenario: account-reminders / A reminder that is not possible / Refused reminders
    @Test(arguments: [
        ("set a", "two or more"), ("set a a", "named twice"), ("set b c", "\(a) is in use and must be in the queue"), ("set a nobody@example.com", "is not in `cswap list`"),
        ("add b", "in the queue already"), ("add c --at 4", "from 1 to 3"), ("remove a", "in use"), ("remove b", "needs two accounts"), ("remove c", "not in the queue"),
        ("move b 3", "from 1 to 2"), ("move c 1", "not in the queue"), ("set a b --once", "already"), ("rules", "no rules any more"), ("rules --go-on", "`queue limit --default <pct>`"), ("rules --ask-at 70", "`queue remind <account> <pct>`"),
        ("limit --default 39", "from 40 to 99.9, or 100"), ("limit --default 99.95", "from 40 to 99.9, or 100"), ("limit --default x", "needs a percentage"), ("limit b --default 90", "name only its percentage"),
        ("limit --default 90 --none", "name only its percentage"), ("limit --default 90 --this-week", "name only its percentage"),
        ("remind", "needs an account"), ("remind a", "say when to remind"), ("remind a 0", "1 to 99.9"), ("remind a 100", "1 to 99.9"), ("remind a x", "needs percentages"), ("remind a 80 --none", "needs an account"), ("remind a --none", "has no reminder"),
        ("remind d@example.com 80", "is not in `cswap list`"),
        ("move b", "its new place"), ("add", "needs one account"), ("add c --at one", "must be a place"), ("switch", "needs one account"), ("set a b --at 3", "does not know --at"),
        ("pause now", "needs nothing else"), ("", "say what to do"), ("jump", "does not know `jump`"),
    ])
    func `Wrong input changes nothing`(line: String, error: String) {
        run("set a b")
        let before = h.queue
        let outcome = run(line)
        #expect(outcome.exit == .badArguments)
        #expect(outcome.line.contains(error), "\(outcome.line)")
        #expect(h.queue?.emails == before?.emails && h.queue?.rules == before?.rules && h.queue?.state == .running)
    }

    @Test func `Pause and resume`() {
        h.used[a] = 85
        run("remind a 90")
        run("set a b")
        h.used[a] = 91
        run("pause")
        #expect(h.queue?.state == .paused)
        #expect(h.breakLine() == nil)
        #expect(run("set b a").line.contains("still paused"))
        #expect(run("resume").exit == .switched)
        #expect(h.breakLine() != nil)
        h.active = c
        h.pass(minutes: 1)
        let outcome = run("resume")
        #expect(outcome.exit == .badArguments && outcome.line.contains("queue add \(c)"))
        run("add c")
        #expect(run("resume").exit == .switched)
        #expect(h.queue?.inUse.stored == c && h.queue?.state == .running)
    }

    // spectra-scenario: account-reminders / A percentage is reached / Set late
    @Test func `What has passed when a reminder is set is not told`() {
        h.used[a] = 85
        run("set a b")
        run("remind a 80 90")
        #expect(h.breakLine() == nil)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
        h.used[a] = 90
        h.pass(minutes: 11)
        #expect(h.breakLine() != nil)
    }

    // spectra-scenario: account-reminders / A reminder is set / At two percentages
    @Test func `A reminder is shown and moves no limit`() throws {
        run("set a b")
        let before = h.queue?.leavesAt(h.queue!.accounts[0], start)
        #expect(run("remind a 90 80").exit == .switched)
        let (text, json) = h.subject.show()
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let reminder = try #require((object["accounts"] as? [[String: Any]])?.first?["reminder"] as? [String: Any])
        #expect(text.contains("Reminders: \(a) at 80% and 90%.") && reminder["at"] as? [Double] == [80, 90] && reminder["beforeReset"] as? Bool == false)
        #expect(h.queue?.leavesAt(h.queue!.accounts[0], start) == before && text.contains("50%, until 98%"))
    }

    // spectra-scenario: account-reminders / A reminder is set / Replaced, removed and taken back
    @Test func `A reminder is replaced, removed and taken back`() {
        func reminder() -> [Double]? { (try? h.store.readLimits().get().accounts)?.of(AccountID(a))?.reminder?.at }
        run("remind a 80")
        run("remind a 70")
        #expect(reminder() == [70])
        run("remind a --none")
        #expect(reminder() == nil && (try? h.store.readLimits().get().accounts) == [])
        run("undo")
        #expect(reminder() == [70])
    }

    @Test func `A limit and a reminder leave each other alone`() {
        run("set a b")
        run("limit a 85")
        run("remind a 70")
        #expect(h.queue?.limits.of(AccountID(a))?.always == AccountLimit(85))
        run("limit a --none")
        #expect(h.queue?.limits.of(AccountID(a))?.reminder?.at == [70] && h.queue?.hasOwnLimits == false)
        #expect(run("limit a --none").exit == .badArguments)
    }

    // spectra-scenario: account-reminders / A reminder is set / Without a queue
    @Test func `A reminder needs no queue and stays with the account`() {
        #expect(run("remind a 80").line.contains("Limits and reminders of single accounts, which stay: \(a) reminder at 80%."))
        h.used[a] = 79
        run("set a b")
        run("stop")
        run("set a b")
        h.used[a] = 81
        h.pass(minutes: 11)
        #expect(h.breakLine()?.contains("has used 81%") == true)
    }

    // spectra-scenario: account-limits / The account in use reaches its limit / The default limit of the others
    @Test func `The default limit is for accounts without one of their own`() {
        run("set a b c")
        #expect(run("limit --default 90").exit == .switched && run("limit b 95").exit == .switched)
        func look(_ used: Double) -> String? { h.used[h.active!] = used; _ = h.stepNow(); h.pass(minutes: 4); return h.active }
        #expect(look(89) == a && look(90) == b && look(92) == b && look(95) == c)
    }

    @Test func `That it switches by itself is said in plain words, and stop ends everything`() {
        run("set a b")
        run("pause")
        #expect(run("resume").line.contains("From now on the queue switches accounts by itself, at 98%. This holds until you change it."))
        #expect(h.agent.isRegistered)
        #expect(run("stop").line.hasSuffix("After:\nNo queue."))
        #expect(!h.agent.isRegistered && h.store.read() == .none)
        #expect(h.switches.isEmpty)
    }

    @Test func `Without cswap only the changes that need it are refused`() {
        run("set a b c")
        h.readable = false
        #expect(run("set b a").exit == .cannotRead)
        #expect(run("resume").exit == .cannotRead)
        #expect(run("move c 1").exit == .switched)
        #expect(run("limit --default 70").exit == .switched)
        #expect(run("pause").exit == .switched)
        #expect(run("stop").exit == .switched)
    }

    /// Never the switch itself: another process may hold the lock for as long as `cswap switch` takes.
    @Test func `A change waits for another process and then gives up`() {
        run("set a b")
        #expect(h.store.withLock(waiting: 0) { h.store.withLock(waiting: 0) { true } } == .some(nil))
    }
}
