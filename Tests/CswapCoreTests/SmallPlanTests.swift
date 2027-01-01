import Foundation
import Testing
@testable import CswapCore

/// Accounts with a small plan. a is in use, and cswap would take b.
struct SmallPlanTests {
    let h = QueueHarness(), hour: TimeInterval = 3600, day: TimeInterval = 86400

    init() {
        h.proposes = 2
        h.plans = [a: "Ultra", b: "Pro", c: "Ultra"]
    }

    /// What Claude reads before the next prompt after a rate limit, and the notification.
    func afterLimit() -> (text: String, notice: String) {
        let store = PendingStore(root: h.data.appendingPathComponent(UUID().uuidString))
        let notice = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: h.reader, store: store, queue: h.hints, now: h.clock)
        return (PendingHintHook.handle(sessionID: "s1", prompt: "hello", store: store, now: h.clock), notice)
    }

    func preview() -> String {
        let output = UsageTools.preview(reader: h.reader, hints: h.hints, now: h.clock)
        #expect(!output.isError)
        return output.texts.joined()
    }

    // spectra-scenario: switch-proposal / cswap would take a small plan / A larger one is there
    @Test func `An account with a larger plan is proposed in its place`() {
        h.plans[c] = "Max 5x"
        h.five[c] = (20, start + 2 * hour)
        let (text, notice) = afterLimit()
        for text in [text, preview()] {
            #expect(text.contains("cswap-connector proposes switching to account 3 (\(c))") && text.contains("cswap switch 3") && !text.contains("cswap switch 2"), "\(text)")
            #expect(text.contains("account 2 (\(b)), which has a small plan (Pro); account 3 has a larger one (Max 5x)") && text.contains(ProposalText.consentSentence))
        }
        #expect(text.contains(ProposalText.ownWords) && notice.contains("The next one could be account 3 (\(c))") && !notice.contains(b), "\(notice)")
        #expect(h.switches.isEmpty)
    }

    // spectra-scenario: switch-proposal / cswap would take a small plan / Which plans are small
    @Test(arguments: [("Pro", true), ("Team", true), ("Free", true), ("Enterprise", false), ("Max 5x", false), ("Max 20x", false), (nil, false)] as [(String?, Bool)])
    func `Three plans are small`(plan: String?, isSmall: Bool) {
        h.plans[b] = plan
        for text in [afterLimit().text, preview()] {
            #expect(text.contains(isSmall ? "cswap switch 3" : "cswap switch 2") && text.contains("small plan") == isSmall, "\(text)")
            #expect(isSmall || text.contains("cswap proposes switching to account 2"))
        }
    }

    // spectra-scenario: switch-proposal / cswap would take a small plan / The soonest reset
    @Test func `Of several larger ones the one that resets first is proposed`() {
        let d = "d@example.com"
        h.keys = [a, b, c, d]
        (h.plans[d], h.used[d], h.resets[d]) = ("Ultra", 50, start + 2 * day)
        #expect(preview().contains("cswap switch 4"))
        h.resets[d] = start + 7 * day
        #expect(preview().contains("cswap switch 3"))
    }

    @Test func `An account with an unknown plan is not taken in its place`() {
        h.plans[c] = nil
        #expect(preview().contains("cswap switch 2") && preview().contains("Its plan is small (Pro). There is no other account with a larger plan."))
    }

    // spectra-scenario: switch-proposal / No larger one can be used / Each reason
    @Test(arguments: [("full", "full"), ("5 hours", "5-hour limit"), ("disabled", "disabled in cswap"), ("unknown", "usage unknown"), ("skipped", "skipped until"), ("limit", "at its limit of 60%"),
                      ("soon", "resets within an hour"), ("model", "Fable at 100%"), ("queue", "at 60% or more, where it would be left again")])
    func `The small one is proposed with the reasons against the larger ones`(reason: String, said: String) {
        h.plans[b] = "Team"
        switch reason {
        case "full": h.used[c] = 99
        case "5 hours": h.five[c] = (100, start + 2 * hour)
        case "disabled": h.disabled = [c]
        case "unknown": h.used[c] = .some(nil)
        case "skipped": #expect(h.subject.run(["set", a, c]).exit == .switched && h.subject.run(["skip", c]).exit == .switched && h.subject.run(["stop"]).exit == .switched)
        case "soon": h.resets[c] = start + hour / 2
        case "model": h.models = [c: 100]
        case "queue":
            h.used[c] = 65
            #expect(h.subject.run(["set", a, c]).exit == .switched && h.subject.run(["rules", "--leave-at", "60"]).exit == .switched && h.subject.run(["pause"]).exit == .switched)
        default: h.used[c] = 60; #expect(h.subject.run(["limit", c, "60"]).exit == .switched)
        }
        let (text, notice) = afterLimit()
        for text in [text, preview()] {
            #expect(text.contains("cswap proposes switching to account 2 (\(b))") && text.contains("Its plan is small (Team). The ones with a larger plan are not proposed: account 3 (\(c)): \(said)") && !text.contains("cswap switch 3"), "\(text)")
        }
        #expect(notice.contains("cswap would switch to account 2"))
    }

    // spectra-scenario: switch-proposal / No larger one can be used / What cannot be read
    // spectra-scenario: usage-mcp-tools / Preview proposes without switching / The accounts cannot be read
    @Test func `cswap's choice stays when something cannot be read`() throws {
        h.readable = false
        let unread = "The plans of the accounts were not compared, because cswap could not be read in time, so this can be an account with a small plan."
        let (text, notice) = afterLimit()
        for text in [text, preview()] { #expect(text.contains("cswap proposes switching to account 2 (\(b))") && text.contains(unread) && text.contains("cswap switch 2"), "\(text)") }
        #expect(text.contains(ProposalText.ownWords) && notice.contains("cswap would switch to account 2"))
        h.readable = true
        #expect(!preview().contains(unread) && !afterLimit().text.contains(unread))
        #expect(preview().contains("cswap switch 3"))
        try FileManager.default.createDirectory(at: h.store.folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: h.store.limitsFile)
        #expect(preview().contains("cswap switch 2") && !preview().contains("small"))
        #expect(UsageTools.preview(reader: h.reader, now: h.clock).texts.joined().contains("cswap switch 2"))
    }

    // spectra-scenario: switch-proposal / cswap would take a small plan / A model that is full on both
    @Test func `A model that is used up on both accounts is no reason`() {
        h.models = [b: 100, c: 100]
        #expect(preview().contains("cswap switch 3") && afterLimit().text.contains("cswap switch 3"))
        h.models = [c: 100]
        #expect(preview().contains("cswap switch 2"))
    }

    @Test func `A window of a model that is not full or is over does not count`() throws {
        h.models = [c: 98]
        #expect(preview().contains("cswap switch 3"))
        func chosen(_ reset: String) throws -> Int {
            let text = listJSON(active: a, [Row(email: a, plan: "Ultra"), Row(email: b, seven: 5, plan: "Pro"), Row(email: c, seven: 5, scoped: 100, plan: "Ultra")])
            let list = accounts(text.replacingOccurrences(of: "\"name\":\"Fable\"", with: "\"name\":\"Fable\",\"resetsAt\":\"\(reset)\""))
            #expect(list[2].usage?.scoped?.first?.resetsAt == reset)
            return AccountChoice.between(AccountRef(number: 2, email: b), and: list, h.hints.settings(list, start), start).target.number
        }
        #expect(try chosen(SwitchAt.timestamp(start - hour)) == 3)
        #expect(try chosen(SwitchAt.timestamp(start + hour)) == 2)
    }

    @Test func `An address that fits two accounts is named as the reason`() {
        let list = accounts(listJSON(active: a, [Row(email: a, plan: "Ultra"), Row(email: b, seven: 5, plan: "Pro"), Row(email: c, seven: 5, plan: "Ultra"), Row(email: c, seven: 6, plan: "Ultra")]))
        let choice = AccountChoice.between(AccountRef(number: 2, email: b), and: list, h.hints.settings(list, start), start)
        #expect(!choice.isOther && choice.note?.contains("account 3 (\(c)): its address fits more than one account") == true, "\(choice)")
    }

    @Test func `Of two accounts that are marked as in use none is proposed`() {
        let list = accounts(listJSON(active: a, [Row(email: a, plan: "Ultra"), Row(email: b, seven: 5, plan: "Pro"), Row(email: c, seven: 5, plan: "Ultra")]).replacingOccurrences(of: "\"active\":false", with: "\"active\":true"))
        #expect(list.filter { $0.active == true }.count == 3)
        let choice = AccountChoice.between(AccountRef(number: 2, email: b), and: list, h.hints.settings(list, start), start)
        #expect(!choice.isOther && choice.target.number == 2 && choice.note?.contains("account 3 (\(c)): marked as in use too") == true, "\(choice)")
    }

    // spectra-scenario: switch-proposal / cswap would take a small plan / A queue that has read the accounts
    @Test func `The hook reads the accounts once`() {
        h.set([a, b]) { $0.accounts[1].used7d = 100 }
        h.used[b] = 100
        let before = h.reads
        #expect(afterLimit().text.contains("cswap switch 3") && h.reads == before + 1)
    }

    /// A slow answer of the first read leaves less time for the second one.
    private final class SlowCswap: CommandRunner, @unchecked Sendable {
        var timeouts: [TimeInterval] = []
        func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
            timeouts.append(timeout)
            guard arguments == Reader.dryRunArguments else { throw CommandFailure.timedOut }
            Thread.sleep(forTimeInterval: 1.3)
            return CommandResult(exitCode: 0, stdout: Data(Fixture.text("dryrun_switch.jsonl").utf8))
        }
    }

    // spectra-scenario: usage-mcp-tools / Preview proposes without switching / A slow cswap
    @Test func `Both reads of the preview share their time`() {
        let cswap = SlowCswap()
        let output = UsageTools.preview(reader: Reader(runner: cswap, platformSupported: true), hints: h.hints, now: h.clock)
        #expect(!output.isError && output.texts.joined().contains("cswap switch 2"))
        #expect(cswap.timeouts.count == 2 && cswap.timeouts[0] <= 5 && cswap.timeouts[1] <= StopFailureHook.readTime - 1.3, "\(cswap.timeouts)")
    }

    @Test func `Without an account in use nothing is chosen in place of cswap`() {
        h.active = nil
        #expect(preview().contains("cswap switch 2") && !preview().contains("small"))
    }

    // spectra-scenario: switch-proposal / The user has put it into the queue / Team before Ultra
    @Test func `In a queue the plan does not count`() {
        h.plans[b] = "Team"
        h.set()
        let text = afterLimit().text
        #expect(text.contains("Next in the queue is \(b)") && text.contains("queue switch \(b)") && !text.contains("small"), "\(text)")
    }

    // spectra-scenario: switch-proposal / cswap would take a small plan / The user keeps the small one back
    @Test func `A small one that is kept back gives way to a larger one too`() {
        #expect(h.subject.run(["limit", b, "30"]).exit == .switched)
        #expect(afterLimit().text.contains("cswap switch 3"))
        h.used[c] = 100
        #expect(afterLimit().text.contains("at its limit of 30%") && !afterLimit().text.contains("cswap switch 2"))
    }
}
