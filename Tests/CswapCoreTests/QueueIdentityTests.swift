import Foundation
import Testing
@testable import CswapCore

/// A yes counts for what the user saw, and for the account that they meant.
struct QueueIdentityTests {
    let h = QueueHarness()
    let lower: [String: Any] = ["action": "defaultLimit", "limitAt": 90], resume: [String: Any] = ["action": "resume"]

    func run(_ arguments: String...) -> SwitchAtOutcome { h.subject.run(arguments) }

    /// Shows the dialog for `input`, lets something happen, and then says yes to `call`, which is the same input unless it is given.
    func yes(to input: [String: Any], call: [String: Any]? = nil, meanwhile: () -> Void = {}) throws -> ToolOutput {
        func change(_ input: [String: Any], _ answer: DialogAnswer?) -> ToolStep {
            QueueTools.change(h.subject, input: Data(jsonString(input).utf8), answer: answer)
        }
        guard case .ask(let asked) = change(input, nil) else { throw CommandFailure.notFound }
        meanwhile()
        guard case .done(let output) = change(call ?? input, DialogAnswer(.yes, to: asked)) else { throw CommandFailure.notFound }
        return output
    }

    // MARK: - The dialog

    // spectra-scenario: usage-mcp-tools / The queue changes while the dialog is open / The same text, but another percentage
    @Test func `A yes to one percentage does not count for another one with the same text`() throws {
        h.set()
        let output = try yes(to: ["action": "defaultLimit", "limitAt": 97.94], call: ["action": "defaultLimit", "limitAt": 97.86])
        #expect(output.isError && output.texts[0].contains("while the dialog was open"))
        #expect(h.queue?.rules == Queue.Rules())
    }

    // spectra-scenario: usage-mcp-tools / The queue changes while the dialog is open / Changed by hand meanwhile
    @Test(arguments: [["limit --default 95", "pause"], ["pause", "resume"], ["set 2 1 3", "set 1 2 3"], ["stop", "set 1 2 3"], ["limit --default 97"], ["limit 2 60"], ["pause"]])
    func `A yes does not count after another change of the queue`(commands: [String]) throws {
        h.set()
        var after: Queue?
        let output = try yes(to: lower) {
            for command in commands { #expect(h.subject.run(command.split(separator: " ").map(String.init)).exit == .switched) }
            after = h.queue
        }
        #expect(output.isError && output.texts[0].contains("while the dialog was open"), "\(commands)")
        #expect(h.queue?.rules == after?.rules && h.queue?.state == after?.state && h.queue?.emails == after?.emails)
    }

    @Test func `A yes does not count after a switch`() throws {
        h.set()
        #expect(try yes(to: lower) { _ = h.subject.answer(b) }.isError)
        #expect(h.queue?.rules.leaveAt == 98)
    }

    // spectra-scenario: usage-mcp-tools / Only the usage or a reset changes meanwhile / An account has reset
    @Test func `A reset while the dialog is open does not matter`() throws {
        h.resets[b] = start + 3600 * 2
        h.set { $0.stop("x", start) }
        let output = try yes(to: resume) {
            h.pass(minutes: 180)
            h.resets[b] = start + 7200 + 7 * 86400
            h.used[a] = 61
            h.subject.note(h.list)
        }
        #expect(!output.isError && h.queue?.emails == [a, c, b] && h.queue?.state == .running)
    }

    // MARK: - The account that was meant

    // spectra-scenario: account-identity / Registered while the numbers change / The accounts stay
    @Test func `switch-at registers the accounts that were found, whatever their numbers are then`() throws {
        h.shareOneEmail(teamPlan: "Max 20x")
        let options = try SwitchAtOptions(from: "1", to: "3", at: 95, until: start + 3600, interval: 60, dryRun: false).resolved(in: h.list).get()
        h.keys = [aTeam, b, aHome]
        #expect(h.subject.register(options).exit == .switched)
        #expect(h.queue?.emails == [aHome, aTeam] && h.queue?.inUse.stored == aHome)
    }

    // spectra-scenario: account-identity / The numbers have changed / Refused until it was shown again
    @Test func `A number that means another account by now is refused once`() {
        h.set()
        h.keys = [a, c, b]
        for command in [["switch", "3"], ["remove", "3"]] {
            h.set([a, b, c])
            h.store.save({ var queue = h.queue!; queue.listed = [a, b, c].enumerated().map { ListedAccount(accounts(queueList(active: a, [:]))[$0.offset]) }; return queue }())
            let refused = h.subject.run(command)
            #expect(refused.exit == .badArguments && refused.line.contains("the numbers have changed"), "\(refused.line)")
            #expect(h.numbers.isEmpty && h.queue?.emails == [a, b, c])
        }
        #expect(run("switch", "3").exit == .switched && h.active == b, "the queue has shown the new numbers")
    }

    // spectra-scenario: account-identity / The numbers changed since they were shown / A dry run
    @Test func `A dry run is refused once too`() {
        h.set()
        h.keys = [a, c, b]
        #expect(run("set", "1", "3", "2", "--dry-run").line.contains("the numbers have changed"))
        #expect(h.queue?.names.listed(AccountID(c))?.number == 2 && h.queue?.emails == [a, b, c])
        #expect(run("set", "1", "3", "2", "--dry-run").exit == .switched)
    }

    // spectra-scenario: usage-mcp-tools / The yes comes late / After an hour
    @Test func `A yes counts for an hour`() throws {
        h.set { $0.stop("x", start) }
        func answer(after minutes: Double) throws -> ToolOutput {
            func change(_ answer: DialogAnswer?) -> ToolStep { QueueTools.change(h.subject, input: Data(jsonString(resume).utf8), answer: answer) }
            guard case .ask(let asked) = change(nil), case .done(let output) = change(DialogAnswer(.yes, to: asked, after: minutes * 60)) else { throw CommandFailure.notFound }
            return output
        }
        let late = try answer(after: 61)
        #expect(late.isError && late.texts[0].contains("nothing was changed") && late.texts[0].contains("more than one hour"))
        #expect(h.queue?.state == .paused)
        #expect(try !answer(after: 59).isError && h.queue?.state == .running)
    }

    // spectra-scenario: account-identity / The numbers have changed / A yes to a proposal
    @Test func `The name in a text means the account of that text`() {
        h.shareOneEmail(teamPlan: "Max 20x")
        h.used[aHome] = 85
        h.set([aHome, aTeam, b])
        h.remind(aHome)
        #expect(h.breakLine()?.contains("switches to \(a) (account 3)") == true)
        h.keys = [b, aTeam, c, aHome]
        #expect(run("switch", "\(a) (account 3)").exit == .switched)
        #expect(h.active == aTeam)
    }

    // MARK: - It is this account

    // spectra-scenario: account-identity / The organization is missing / Not taken for the target
    @Test func `A row without an organization is not taken for an account that has one`() {
        let list = queueList(active: a, [:], keys: [a, b])
        let cswap = ScriptedCswap([.result(0, list)])
        let result = AccountSwitcher(runner: cswap).attempt(AccountID(aTeam), in: accounts(queueList(active: b, [:], keys: [aTeam, b])), reader: Reader(runner: cswap, platformSupported: true))
        #expect(result.error?.contains("is active") == true)
        h.shareOneEmail()
        h.active = b
        h.set { $0.attempt = .init(from: AccountID(b), to: AccountID(aTeam), at: start, why: "x", by: .answer, toUsed: "20%", limits: LimitErrors()) }
        h.subject.note(accounts(list))
        #expect(h.queue?.state == .paused)
    }

    // spectra-scenario: account-identity / Two accounts have it / Only a new order ends it
    @Test func `An old file that was unclear once stays so until its order is set`() {
        h.shareOneEmail()
        _ = h.store.withLock(waiting: 1, creating: true) { h.store.save(Queue([a, b], inUse: a, now: start)) }
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused)
        h.keys = [aTeam, b]
        h.active = aTeam
        h.subject.note(h.list)
        #expect(run("resume").exit == .badArguments && h.queue?.state == .paused)
        #expect(run("set", "1", "2").exit == .switched && run("resume").exit == .switched)
        #expect(h.queue?.emails == [aTeam, b])
    }
}
