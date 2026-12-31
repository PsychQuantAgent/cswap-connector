import Foundation
import Testing
@testable import CswapCore

/// Two accounts with the same email address: a personal one with the number 1 and one of a team with the number 3.
struct SameEmailTests {
    let h = QueueHarness()
    let home = "\(a) (Max 20x)", team = "\(a) (Team)"

    init() { h.shareOneEmail() }

    @discardableResult
    func run(_ arguments: String...) -> SwitchAtOutcome { h.subject.run(arguments) }

    // MARK: - Told apart

    // spectra-scenario: account-identity / Both are in the queue / The team account comes next
    @Test func `Each has its own place and usage, and one can follow the other`() {
        h.used[aHome] = 85
        h.set([aHome, aTeam, b])
        #expect(h.queue?.accounts.map(\.used7d) == [85, 20, 40])
        let line = h.breakLine()
        #expect(line?.contains("\(home) has used 85%") == true && line?.contains("Next is \(team) with 80% left") == true)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
        #expect(h.queue?.accounts.map(\.askedAt) == [85, nil, nil])
    }

    // spectra-scenario: account-identity / A switch by hand between the two / Noticed although the email address is the same
    @Test func `A switch by hand between the two pauses the queue`() {
        h.set()
        h.active = aTeam
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.queue?.inUse.stored == aTeam)
        #expect(h.queue?.stopped?.text == "the account in use was changed by hand, from \(home) to \(team)")
    }

    // spectra-scenario: account-identity / An older cswap / Without the field
    @Test func `Without organizationUuid the email address is the identity`() {
        let h = QueueHarness()
        #expect(h.list.allSatisfy { $0.organizationUuid == nil })
        #expect(h.subject.run(["set", a, b, c]).exit == .switched)
        #expect(h.subject.run(["switch", b]).exit == .switched)
        #expect(h.queue?.inUse.stored == b && h.queue?.state == .running && h.active == b)
    }

    @Test func `An older cswap that has lost the field still means the same accounts`() {
        let h = QueueHarness()
        h.keys = [aHome, b, c]
        h.active = aHome
        h.set()
        h.keys = [a, b, c]
        h.active = a
        h.subject.note(h.list)
        #expect(h.queue?.state == .running && h.queue?.emails == [aHome, b, c] && h.queue?.accounts[0].known == true)
        #expect(h.subject.run(["switch", b]).exit == .switched)
    }

    @Test func `A personal account without an organization is not taken for the one of the team`() {
        let known = try! JSONDecoder().decode(ListPayload.self, from: Data(#"{"accounts":[{"number":1,"email":"a@example.com","organizationUuid":""}]}"#.utf8)).accounts
        #expect(known.matching(AccountID(aTeam)).isEmpty)
        #expect(known.matching(known[0].id).count == 1 && known.matching(AccountID(a)).count == 1)
        #expect(AccountID(stored: known[0].id.stored) == known[0].id && known[0].id != AccountID(a))
    }

    // MARK: - Switching

    // spectra-scenario: account-identity / From one to the other / There and back
    @Test func `Switched between the two by number`() {
        h.set()
        #expect(run("switch", "3").line.hasPrefix("switched: \(team) is in use now"))
        #expect(h.active == aTeam && h.queue?.inUse.stored == aTeam && h.queue?.state == .running)
        h.pass(minutes: 4)
        #expect(run("switch", home).exit == .switched)
        #expect(h.numbers == [3, 1] && h.active == aHome)
        #expect(h.history.map(\.from.stored) == [aHome, aTeam] && h.history.map(\.to.stored) == [aTeam, aHome])
        #expect(h.notices.map(\.to) == [team, home] && h.notices.first?.from == home)
        #expect(h.subject.show().text.contains("\(home) -> \(team)"))
    }

    @Test(arguments: [("1", aHome), ("3", aTeam)])
    func `From another account to each of them`(number: String, target: String) {
        h.active = b
        h.set()
        #expect(run("switch", number).exit == .switched)
        #expect(h.active == target && h.queue?.inUse.stored == target)
    }

    @Test func `A queue that goes on takes the right one`() {
        h.used = [aHome: 99, b: 99, aTeam: 20]
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(!h.subject.step())
        #expect(h.numbers == [3] && h.queue?.inUse.stored == aTeam)
        #expect(h.notices.first?.why == "\(home) had used 99%")
    }

    // spectra-scenario: account-identity / cswap activates the wrong one / The personal account instead of the team account
    @Test func `The other account with the same email address does not count as the target`() {
        h.active = b
        h.activates = [aTeam: aHome]
        h.set()
        let outcome = run("switch", "3")
        #expect(outcome.exit == .switchFailed && outcome.line == "not switched to \(team): \(home) is in use now")
        #expect(h.history.isEmpty && h.notices.isEmpty)
        #expect(h.queue?.state == .paused && h.queue?.inUse.stored == aHome)
        #expect(h.queue?.stopped?.text == "\(home) is in use after a switch to \(team)")
    }

    // spectra-scenario: account-identity / The numbers have changed / Moved to another number
    @Test func `The number is that of the list just read`() {
        let h = QueueHarness()
        h.set()
        h.keys = [c, a, b]
        #expect(h.subject.run(["switch", c]).exit == .switched)
        #expect(h.numbers == [1] && h.active == c)
    }

    // spectra-scenario: account-identity / Not one account / Listed twice
    @Test(arguments: [([a, b, b], "cswap lists \(b) more than once"), ([a, c], "\(b) is not in cswap any more")])
    func `Without exactly one such account nothing is switched`(keys: [String], error: String) {
        let list = listJSON(active: a, keys.map { Row(email: $0, seven: 5) })
        let cswap = ScriptedCswap([.result(0, list)])
        let result = AccountSwitcher(runner: cswap).attempt(AccountID(b), in: accounts(list), reader: Reader(runner: cswap, platformSupported: true))
        #expect(result.error == error && cswap.calls.isEmpty)
    }

    // MARK: - Naming

    // spectra-scenario: account-identity / An email address of two accounts / The candidates
    @Test func `An email address of two accounts is refused with both`() {
        h.set([aHome, b])
        let before = h.queue
        for command in ["add", "switch", "remove"] {
            let outcome = run(command, a)
            #expect(outcome.exit == .badArguments && outcome.line.contains("fits more than one account: 1 (Max 20x), 3 (Team)"), "\(outcome.line)")
        }
        #expect(run("set", a, b).exit == .badArguments)
        #expect(h.queue?.accounts == before?.accounts && h.numbers.isEmpty)
        let options = SwitchAtOptions(from: b, to: a, at: 95, until: nil, interval: 60, dryRun: false)
        guard case .failure(let error) = options.resolved(in: h.list) else { return #expect(Bool(false)) }
        #expect(error.message.hasPrefix("--to \(a) fits more than one account: 1 (Max 20x), 3 (Team)"))
    }

    // spectra-scenario: account-identity / By number, alias or shown name / Added, moved and removed
    @Test func `Added by number, moved by alias, removed by the shown name`() {
        h.aliases = [aTeam: "team"]
        h.set([aHome, b])
        #expect(run("add", "3").exit == .switched)
        #expect(h.queue?.emails == [aHome, b, aTeam])
        #expect(run("move", "team", "2").exit == .switched)
        #expect(h.queue?.emails == [aHome, aTeam, b])
        // Also without cswap, from what was read last.
        h.readable = false
        #expect(run("remove", team).exit == .switched)
        #expect(h.queue?.emails == [aHome, b])
    }

    @Test func `A name that fits no account, and one account named twice`() {
        #expect(run("set", "1", "9").line == "the account 9 is not in `cswap list`")
        #expect(run("set", "1", "nobody").line == "the account nobody is not in `cswap list`")
        #expect(run("set", "1", home, "2").line == "an account is named twice")
        #expect(run("set", "1", "2", "3").exit == .switched && h.queue?.emails == [aHome, b, aTeam])
    }

    // spectra-scenario: account-identity / By number, alias or shown name / One switch in advance
    @Test func `switch-at between the two`() {
        func list(_ used: Double, active: String) -> StubRunner.Response {
            .result(0, listJSON(active: active, [Row(email: aHome, seven: used, plan: "Max 20x"), Row(email: b, seven: 1), Row(email: aTeam, five: 0, seven: 5, fiveResets: "", plan: "Team")]))
        }
        let run = SwitchAtHarness(ScriptedCswap([list(94, active: aHome), list(95, active: aHome), list(95, active: aHome), list(95, active: aTeam)]))
        let outcome = run.run(at: 95, from: "1", to: "3")
        #expect(outcome.exit == .switched && outcome.line == "switched: \(team) is now active (\(home) reached 95%)")
        #expect(run.cswap.switches == [["switch", "3", "--json"]])
        #expect(run.notices.map(\.to) == [team] && run.lines[0].contains("from \(home) to \(team)"))
        #expect(SwitchAtHarness(ScriptedCswap([list(94, active: aHome)])).run(from: "1", to: home).line == "--from and --to are the same account")
        // Someone switched by hand to the other one.
        let other = SwitchAtHarness(ScriptedCswap([list(94, active: aTeam)])).run(from: "1", to: "2")
        #expect(other.exit == .activeChanged && other.line == "not switched: the active account is \(team), not \(home)")
    }

    @Test func `switch-at does not take the wrong one for its target`() {
        func list(_ active: String) -> StubRunner.Response {
            .result(0, listJSON(active: active, [Row(email: aHome, seven: 5, plan: "Max 20x"), Row(email: b, seven: 99), Row(email: aTeam, seven: 5, plan: "Team")]))
        }
        let run = SwitchAtHarness(ScriptedCswap([list(b), list(b), list(aHome)]))
        let outcome = run.run(from: b, to: "3")
        #expect(outcome.exit == .activeChanged && outcome.line == "not switched: the active account is \(home), not \(b)")
        #expect(run.cswap.switches == [["switch", "3", "--json"]] && run.notices.isEmpty)
        #expect(run.lines.contains("switch attempt failed: \(home) is active; trying again"))
    }

    @Test func `switch-at in the background between the two`() throws {
        let options = try SwitchAtOptions(from: "1", to: "3", at: 95, until: start + 3600, interval: 60, dryRun: false).resolved(in: h.list).get()
        #expect(h.subject.register(options).line.hasPrefix("registered: will switch from \(home) to \(team)"))
        #expect(h.subject.status().hasPrefix("registered: from \(home) to \(team) at 95%"))
        h.used[aHome] = 95
        h.pass(minutes: 1)
        h.subject.runStep()
        #expect(h.numbers == [3] && h.queue?.state == .ended)
    }

    // MARK: - Shown

    // spectra-scenario: account-identity / Two plans / The plan is shown
    @Test func `The plan is shown, and never the organization`() throws {
        h.set()
        _ = run("switch", "3")
        let (text, json) = h.subject.show()
        #expect(text.contains("1. \(home)") && text.contains("3. \(team)") && text.contains("2. \(b)  ") && !text.contains("\(b) ("))
        let object = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let rows = try #require(object["accounts"] as? [[String: Any]])
        #expect(rows.map { $0["number"] as? Int } == [1, 2, 3] && rows.map { $0["plan"] as? String } == ["Max 20x", "Max 20x", "Team"])
        #expect(rows.map { $0["account"] as? String } == [home, b, team] && object["inUse"] as? String == team)
        let agreed = QueueText.agreement(from: nil, to: h.queue.map { var queue = $0; queue.rules.goOnWithoutAnswer = true; return queue }) ?? ""
        #expect(agreed.contains("Order: \(home), \(b), \(team) (in use)"))
        for text in [text, json, agreed, h.hints.forNewSession() ?? ""] { #expect(!text.contains("org-") && !text.isEmpty) }
    }

    @Test func `The names fit into the three lines of the dialog`() {
        h.set { $0.rules.goOnWithoutAnswer = true }
        let lines = (QueueText.agreement(from: nil, to: h.queue) ?? "").split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 3 && lines.allSatisfy { $0.count <= 90 }, "\(lines)")
        #expect(lines.last == "All Claude Code sessions change with it. This holds until you change it.")
    }

    // spectra-scenario: account-identity / The same plan / The number is shown
    @Test(arguments: ["Max 20x", nil])
    func `With the same plan or an unknown one the number is shown`(plan: String?) {
        h.shareOneEmail(teamPlan: plan)
        h.set()
        #expect(h.queue.map { $0.name($0.accounts[2].id) } == "\(a) (account 3)")
        #expect(h.queue.map { $0.name($0.accounts[0].id) } == (plan == nil ? home : "\(a) (account 1)"))
        #expect(run("remove", "\(a) (account 3)").exit == .switched)
    }

    @Test func `An account that cswap no longer lists keeps its name`() {
        h.set()
        h.missing = [aTeam]
        h.subject.note(h.list)
        let text = h.subject.show().text
        #expect(text.contains("\(team)  ") && text.contains("passed over: not in cswap any more"))
    }

    @Test func `The commands that Claude gets name the right one`() {
        h.used[aHome] = 85
        h.set([aHome, aTeam, b])
        _ = h.breakLine()
        #expect(h.hints.forPrompt("s1")?.contains("queue switch '\(team)'`") == true)
        let proposal = h.hints.afterLimit(h.reader, h.clock)
        #expect(proposal?.number == 3 && proposal?.name == team && proposal?.text.contains("queue switch '\(team)'`") == true)
        #expect(run("switch", team).exit == .switched)
        #expect(ProposalText.render(AccountRef(number: 3, email: a), trigger: "x").contains("cswap switch 3\nThis terminal only: cswap run 3"))
    }

    @Test func `A session start with the other account does not count as told`() {
        let notices = NoticeStore(root: h.data)
        let hook = SwitchNoticeHook(notices: notices, stopped: nil, pending: PendingStore(root: h.data))
        h.set()
        _ = run("switch", "3")
        notices.write(h.notices[0])
        h.active = aHome
        hook.showedAccounts(h.list, session: "s1", now: h.clock)
        #expect(!hook.afterTools(HookInput(sessionID: "s1", error: nil), now: h.clock).isEmpty)
        h.active = aTeam
        hook.showedAccounts(h.list, session: "s2", now: h.clock)
        #expect(hook.afterTools(HookInput(sessionID: "s2", error: nil), now: h.clock).isEmpty)
    }

    @Test func `The estimate stands below the account in use`() {
        let estimate = UsageEstimate(account: AccountID(aTeam), windows: [.init(kind: .sevenDay, outcome: .full)], missesUse: false)
        h.active = aTeam
        #expect(AccountsBlock().render(h.list, estimate: estimate).hasSuffix("    estimate: 7d is full"))
        h.active = aHome
        #expect(!AccountsBlock().render(h.list, estimate: estimate).contains("estimate"))
    }

    // MARK: - Files from before

    // spectra-scenario: account-identity / One account has the email address / Taken over
    @Test func `An older file takes over the identities`() {
        h.keys = [aHome, "\(b) org-b"]
        var queue = Queue([a, b], inUse: a, now: start)
        queue.accounts[0].askedAt = 85
        _ = h.store.withLock(waiting: 1, creating: true) { h.store.save(queue) }
        #expect(h.queue?.emails == [a, b])
        h.active = aHome
        h.subject.note(h.list)
        #expect(h.queue?.emails == [aHome, "\(b) org-b"] && h.queue?.inUse.stored == aHome)
        #expect(h.queue?.state == .running && h.queue?.accounts[0].askedAt == 85)
    }

    // spectra-scenario: account-identity / Two accounts have it / Which one is not known
    @Test func `An older file with an email address of two accounts pauses`() {
        let queue = Queue([a, b], inUse: a, now: start)
        _ = h.store.withLock(waiting: 1, creating: true) { h.store.save(queue) }
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text.contains("\(a) fits more than one account") == true)
        #expect(h.breakLine()?.contains("fits more than one account") == true)
        #expect(run("resume").exit == .badArguments && h.queue?.state == .paused)
        #expect(run("set", "1", "2").exit == .switched)
        #expect(run("resume").exit == .switched && h.queue?.state == .running && h.queue?.emails == [aHome, b])
        #expect(h.numbers.isEmpty)
    }
}
