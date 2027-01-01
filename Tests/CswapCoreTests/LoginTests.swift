import Foundation
import Testing
@testable import CswapCore

/// Accounts that the user has to sign in again. a is in use in a queue of a, b and c.
struct LoginTests {
    let h = QueueHarness(), hour: TimeInterval = 3600, day: TimeInterval = 86400

    init() {
        // Far enough for none of the questions about quota that expires.
        h.resets = [a: start + 6 * day, b: start + 6.5 * day, c: start + 6.9 * day]
    }

    private func lineAfter(hours: Double) -> String? {
        h.clock = start + hours * hour
        return h.breakLine()
    }

    // MARK: - What is shown

    // spectra-scenario: account-login / The block / Each state
    @Test func `The block says what to do about a login`() throws {
        let rows = [
            Row(email: "a@example.com", status: "relogin_required"), Row(email: "b@example.com", status: "token_expired"),
            Row(email: "c@example.com", seven: 5, loginEnds: start + 2 * day), Row(email: "d@example.com", seven: 5, loginEnds: start + 4 * day),
            Row(email: "e@example.com", seven: 5, loginEnds: start - hour), Row(email: "f@example.com", status: "relogin_required", isDisabled: true),
        ]
        let list = accounts(listJSON(active: nil, rows))
        var block = AccountsBlock(timeZone: taipei)
        block.now = { start }
        let lines = block.render(list).split(separator: "\n").dropFirst().map(String.init)
        #expect(lines[0].hasSuffix("sign in again: `cswap login 1`") && lines[2].hasSuffix("login ends \(block.format(start + 2 * day))"), "\(lines)")
        #expect(lines.filter { $0.contains("cswap login") }.count == 1 && lines.filter { $0.contains("login ends") }.count == 1, "\(lines)")
        let json = UsageTools.accountsJSON(list, block: block)
        #expect(json.contains(#""loginExpiresAt":"\#(SwitchAt.timestamp(start + 2 * day))""#) && json.contains(#""loginExpiresAt":null"#))
    }

    @Test func `An end of a login in another form does not fail the list`() {
        let text = listJSON(active: a, [Row(email: a, seven: 5, loginEnds: start)]).replacingOccurrences(of: "\"\(SwitchAt.timestamp(start))\"", with: "1798000000")
        #expect(accounts(text).count == 1 && Login(accounts(text)[0], start) == nil)
    }

    // spectra-scenario: account-login / The next account needs a login / Passed over and back
    @Test func `An account that needs a login keeps its place and is passed over`() throws {
        h.expired = [b]
        h.set()
        let shown = h.subject.run(["show"]).line
        #expect(shown.contains("Next (3rd)") && shown.contains("2nd") && shown.contains(QueueDrawing.heading) && shown.contains(Login.needed), "\(shown)")
        #expect(h.queue?.accounts.map(\.id.email) == [a, b, c] && h.queue?.next(h.clock)?.id.email == c)
        let refused = h.subject.run(["switch", b])
        #expect(refused.exit == .targetUnavailable && refused.line.contains("`cswap login 2` in a terminal of its own"), "\(refused)")
        #expect(h.switches.isEmpty)
        h.expired = []
        #expect(h.subject.run(["show"]).line.contains("Next") && h.queue.map { $0.noting(h.list, h.clock, line: nil).queue.next(h.clock)?.id.email } == b)
        #expect(h.subject.run(["switch", b]).exit == .switched)
    }

    @Test func `A queue that goes on passes over it too`() {
        h.expired = [b]
        h.used[a] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        _ = h.subject.step()
        #expect(h.switches == [c])
    }

    // MARK: - Reminders

    // spectra-scenario: account-login / A login is needed / The next account
    @Test func `The next account is reminded of every 12 hours`() throws {
        h.expired = [b]
        h.set()
        let first = try #require(lineAfter(hours: 0))
        #expect(first == "cswap queue: \(b) has to be signed in again before its turn (`cswap login 2`). Run it in a terminal of its own. The account in use stays.")
        #expect(lineAfter(hours: 0.2) == nil && lineAfter(hours: 11) == nil)
        #expect(lineAfter(hours: 12) == first && lineAfter(hours: 12.2) == nil && h.switches.isEmpty)
    }

    // spectra-scenario: account-login / A login is needed / A later account
    @Test func `A later account is reminded of once a day`() {
        h.expired = [c]
        h.set()
        #expect(lineAfter(hours: 0)?.contains("`cswap login 3`") == true)
        #expect(lineAfter(hours: 12) == nil && lineAfter(hours: 23) == nil)
        #expect(lineAfter(hours: 24)?.contains("`cswap login 3`") == true)
    }

    // spectra-scenario: account-login / A login is needed / Two in one line
    @Test func `All of them are in one line in the order of the queue`() throws {
        h.expired = [c]
        h.loginEnds = [b: start + 2 * day]
        h.set()
        let line = try #require(lineAfter(hours: 0))
        let first = try #require(line.range(of: "the login of \(b) ends")), second = try #require(line.range(of: "\(c) has to be signed in again"))
        #expect(first.lowerBound < second.lowerBound && line.contains("Run each in a terminal") && line.contains("`cswap login 2`") && line.contains("`cswap login 3`"), "\(line)")
        #expect(lineAfter(hours: 1) == nil && lineAfter(hours: 12) != nil)
    }

    // spectra-scenario: account-login / A login is needed / Nothing to remind of
    @Test(arguments: ["disabled", "not in the queue", "in use", "paused", "skipped for good reasons"])
    func `Some accounts are no reason for a reminder`(why: String) {
        h.expired = [b]
        switch why {
        case "disabled": h.disabled = [b]; h.set()
        case "not in the queue": h.set([a, c])
        case "in use": h.expired = [a]; h.set()
        case "paused": h.set(); #expect(h.subject.run(["pause"]).exit == .switched)
        default:
            // A skipped one is not next, so it is a later one.
            h.set()
            #expect(h.subject.run(["skip", b]).exit == .switched)
            #expect(lineAfter(hours: 0) != nil && lineAfter(hours: 12) == nil && lineAfter(hours: 24) != nil)
            return
        }
        #expect(lineAfter(hours: 0) == nil && lineAfter(hours: 25) == nil)
    }

    // spectra-scenario: account-login / A login is needed / cswap could not ask for a while
    @Test func `A reading that failed is no sign of a new login`() {
        h.expired = [b]
        h.set()
        #expect(lineAfter(hours: 0) != nil)
        h.expired = []
        h.used[b] = .some(nil)
        #expect(lineAfter(hours: 1) == nil && h.queue?.accounts[1].needsLogin == true)
        h.expired = [b]
        #expect(lineAfter(hours: 2) == nil && lineAfter(hours: 12) != nil)
    }

    // spectra-scenario: account-login / A login is needed / Signed in meanwhile, while a question was asked
    @Test func `A login is seen also when something else is asked at that break`() {
        h.expired = [b]
        h.set()
        #expect(lineAfter(hours: 0) != nil)
        h.expired = []
        h.used[a] = 81
        #expect(lineAfter(hours: 0.5)?.contains("has used 81%") == true)
        h.expired = [b]
        #expect(lineAfter(hours: 1.5)?.contains("signed in again") == true)
    }

    // spectra-scenario: account-login / A login is needed / Signed in, and expired again
    @Test func `It stops with the login and comes at once the next time`() {
        h.expired = [b]
        h.set()
        #expect(lineAfter(hours: 0) != nil)
        h.expired = []
        #expect(lineAfter(hours: 0.5) == nil && h.queue?.loginToldAt == nil)
        h.expired = [b]
        #expect(lineAfter(hours: 1.5) != nil)
    }

    // spectra-scenario: account-login / A login is needed / With the question
    @Test func `A question about an account says when its login ends`() throws {
        h.used[a] = 81
        h.loginEnds = [b: start + 2 * day]
        h.set()
        let question = try #require(lineAfter(hours: 0))
        #expect(question.contains("Switch now?") && question.contains("Its login ends") && question.contains("`cswap login 2` renews it"), "\(question)")
        let reminder = try #require(lineAfter(hours: 0.25))
        #expect(!reminder.contains("Switch now?") && reminder.contains("the login of \(b) ends"), "\(reminder)")
        #expect(h.queue?.question != nil)
    }

    @Test func `A reminder needs no read of its own`() {
        h.expired = [b]
        h.set()
        let before = h.reads
        #expect(lineAfter(hours: 0) != nil && h.reads == before + 1)
        #expect(lineAfter(hours: 0.1) == nil && h.reads == before + 1)
    }

    // MARK: - switch-at

    // spectra-scenario: account-login / The target needs a login / Waiting and giving up
    @Test func `switch-at names the login as the reason`() {
        let expired = listJSON(active: from, [Row(email: from, seven: 99), Row(email: to, status: "relogin_required")])
        let h = SwitchAtHarness(ScriptedCswap([.result(0, expired)]))
        let outcome = h.run()
        #expect(outcome.exit == .untilPassed && outcome.line.hasSuffix("while b@example.com had to be signed in again"), "\(outcome)")
        #expect(h.lines.filter { $0.contains("waiting until b@example.com is signed in again: `cswap login 2` in a terminal of its own") }.count == 1, "\(h.lines)")
        #expect(h.cswap.switches.isEmpty)
    }

    // spectra-scenario: account-login / The target needs a login / A registered one
    @Test func `A session hears that a registered switch waits for a login`() {
        h.expired = [b]
        h.used[a] = 99
        let registered = h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: 60, dryRun: false))
        #expect(registered.exit == .switched, "\(registered)")
        let text = h.hints.forNewSession() ?? ""
        #expect(text.contains("\(b) has to be signed in again before that") && text.contains("`cswap login 2`"), "\(text)")
        h.expired = []
        h.used[a] = 50
        h.pass(minutes: 3)
        _ = h.subject.step()
        #expect(h.hints.forNewSession()?.contains("signed in") == false)
    }
}
