import Foundation
import Testing
@testable import CswapCore

/// The queue switches by itself.
struct QueueStepTests {
    let h = QueueHarness()

    func goingOn(_ emails: [String] = [a, b, c], _ change: (inout Queue) -> Void = { _ in }) {
        h.set(emails) { change(&$0) }
    }

    // spectra-scenario: account-queue / Limit at night / At 98 percent
    @Test func `At 98 percent it takes the next account that is not full`() {
        h.used = [a: 98, b: 99, c: 10]
        goingOn()
        #expect(!h.subject.step())
        #expect(h.switches == [c] && h.queue?.inUse.stored == c)
        #expect(h.history.map(\.by) == [.queue] && h.notices.count == 1)
        #expect(h.notices.first?.why == "\(a) had used 98%")
    }

    // spectra-scenario: account-queue / Limit at night / Below 98 percent nothing is switched
    @Test func `Quota that expires is never a reason to switch`() {
        h.used[a] = 97
        h.resets[b] = start + 60 * 3600
        goingOn()
        h.remind(b, [], beforeReset: true)
        h.pass(minutes: 40 * 60)
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty)
        #expect(h.breakLine()?.contains("\(b) has ") == true && h.switches.isEmpty, "it only tells")
    }

    /// As version 0.10 and older have stored it.
    func storeWaiting(_ file: URL) throws {
        let text = try String(contentsOf: file, encoding: .utf8), old = text.replacingOccurrences(of: "\"goOnWithoutAnswer\" : true", with: "\"goOnWithoutAnswer\" : false")
        try #require(old != text)
        try old.write(to: file, atomically: true, encoding: .utf8)
    }

    // spectra-scenario: account-queue / A queue that an older version set to wait / Paused after the update
    @Test func `A queue that was set to wait never begins to switch by itself`() throws {
        h.used[a] = 99
        h.set()
        try storeWaiting(h.store.file)
        #expect(!h.subject.step() && h.switches.isEmpty && h.queue?.state == .paused)
        let line = try #require(h.breakLine())
        #expect(line.contains("this queue was set to ask you first") && line.contains("switches by itself at 98%"), "\(line)")
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
        _ = h.subject.step()
        #expect(h.switches.isEmpty)
        #expect(h.subject.run(["resume"]).exit == .switched && h.queue?.state == .running && h.agent.isRegistered)
        h.pass(minutes: 1)
        #expect(!h.subject.step() && h.switches == [b])
    }

    @Test func `Undo does not bring it back running either`() throws {
        #expect(h.subject.change(.set([a, b, c], once: false)).exit == .switched)
        #expect(h.subject.change(.move(c, place: 2)).exit == .switched)
        try storeWaiting(h.store.limitsFile)
        #expect(h.subject.change(.undo).exit == .switched && h.queue?.emails == [a, b, c])
        #expect(h.queue?.rules.goOnWithoutAnswer == true)
        #expect(h.subject.change(.stop).exit == .switched)
        try storeWaiting(h.store.limitsFile)
        #expect(h.subject.change(.undo).exit == .switched && h.queue?.state == .paused)
    }

    // spectra-scenario: account-queue / A queue that an older version set to wait / Still readable for an open session
    @Test func `An open session of an older version can still read the file`() throws {
        /// What it cannot do without.
        struct Old: Decodable { struct Rules: Decodable { let askAt: Double, leaveAt: Double, goOnWithoutAnswer: Bool }; let rules: Rules }
        h.set()
        let rules = try JSONDecoder().decode(Old.self, from: Data(contentsOf: h.store.file)).rules
        #expect(rules.askAt == 80 && rules.leaveAt == 98 && rules.goOnWithoutAnswer)
    }

    // spectra-scenario: account-queue / The real limit / The last hour needs a stopped request
    @Test func `In the last hour only a stopped request counts`() {
        h.used[a] = 100
        h.resets[a] = start + 50 * 60
        goingOn { $0.inUseSince = start - 3600 }
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty)
        h.stop(a)
        h.pass(minutes: 2)
        #expect(!h.subject.step())
        #expect(h.switches == [b])
        #expect(h.notices.first?.why == "\(a) had reached its limit")
    }

    @Test func `The rule 100 percent waits for a stopped request`() {
        h.used[a] = 100
        goingOn { $0.rules.leaveAt = 100; $0.inUseSince = start - 3600 }
        _ = h.subject.step()
        #expect(h.switches.isEmpty)
        h.stop(a)
        h.pass(minutes: 1)
        _ = h.subject.step()
        #expect(h.switches == [b])
    }

    // spectra-scenario: account-queue / Switches that fail / One, two, five, ten
    @Test func `Attempts after failures come less and less often`() {
        h.used[a] = 99
        h.behaviour = Array(repeating: .fails, count: 50)
        goingOn()
        var minutes: [Int] = []
        for minute in 0...30 {
            let before = h.switches.count
            _ = h.subject.step()
            if h.switches.count > before { minutes.append(minute) }
            h.pass(minutes: 1)
        }
        #expect(minutes == [0, 1, 3, 8, 18, 28])
        #expect(h.subject.show().text.contains("The last switch failed and is tried again"))
    }

    // spectra-scenario: account-queue / No queue / Registered only while there is a queue
    @Test func `launchd knows the queue only while there is one`() throws {
        #expect(!h.agent.isRegistered)
        #expect(h.subject.change(.set([a, b], once: false)).exit == .switched)
        #expect(h.agent.isRegistered && h.launchctl.loaded)
        let plist = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: h.agent.plistURL), format: nil) as? [String: Any])
        #expect(plist["ProgramArguments"] as? [String] == [h.program, "queue-step"])
        #expect(plist["StartInterval"] as? Int == 60)
        #expect(plist["KeepAlive"] == nil && plist["RunAtLoad"] == nil)
        // On a busy Mac, `Background` made `cswap list` take 12 seconds instead of half a second, so every look timed out.
        #expect(plist["ProcessType"] == nil)
        #expect(h.subject.change(.stop).exit == .switched)
        #expect(!h.agent.isRegistered && !h.launchctl.loaded)
    }

    @Test func `Without launchd there is no queue`() {
        h.launchctl.bootstrapExit = 5
        let outcome = h.subject.change(.set([a, b], once: false))
        #expect(outcome.exit == .agentFailed && outcome.line.hasPrefix("nothing was changed: launchd did not accept"))
        #expect(h.queue == nil && !h.agent.isRegistered)
    }

    @Test func `When launchd does not confirm the end, the change holds and the answer says so`() {
        _ = h.subject.change(.set([a, b], once: false))
        h.launchctl.bootoutWorks = false
        let outcome = h.subject.change(.stop)
        #expect(outcome.exit == .agentFailed && outcome.line.contains(QueueAgent.notStopped))
        #expect(h.queue == nil)
        // The job starts once more, switches nothing and ends itself.
        #expect(h.subject.step())
    }

    @Test func `A paused queue switches nothing and keeps its job for the time after`() {
        h.used[a] = 99
        goingOn { $0.stop("x", start) }
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty)
    }

    // spectra-scenario: account-reminders / The switch keeps failing / Told after the second failure
    @Test func `A switch that keeps failing is told once`() {
        h.used[a] = 98.5
        goingOn()
        h.behaviour = Array(repeating: .fails, count: 50)
        _ = h.subject.step()
        #expect(h.switches.count == 1 && h.breakLine() == nil, "one failure can be over a minute later")
        for _ in 1...6 { h.pass(minutes: 2); _ = h.subject.step() }
        let line = h.breakLine()
        #expect(line?.contains("The switch from \(a) to \(b) has failed more than once") == true && line?.contains("Keychain locked") == true, "\(line ?? "")")
        for _ in 1...6 { h.pass(minutes: 11); _ = h.subject.step(); #expect(h.breakLine() == nil) }
        h.behaviour = []
        h.pass(minutes: 11)
        _ = h.subject.step()
        #expect(h.active == b && h.queue?.retry.told == nil)
    }

    @Test func `A session start brings no job for a queue that is paused`() {
        h.set { $0.stop("x", start) }
        h.subject.refreshAgent()
        #expect(!h.agent.isRegistered)
        #expect(h.subject.change(.resume).exit == .switched && h.agent.isRegistered)
    }

    @Test func `Undo of the change that let an old queue switch by itself pauses it`() throws {
        h.set()
        #expect(h.subject.change(.defaultLimit(98.5)).exit == .switched)
        let file = h.store.limitsFile, text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("\"goOnWithoutAnswer\" : true"))
        try text.replacingOccurrences(of: "\"goOnWithoutAnswer\" : true", with: "\"goOnWithoutAnswer\" : false").write(to: file, atomically: true, encoding: .utf8)
        #expect(h.queue?.state == .running)
        #expect(h.subject.change(.undo).exit == .switched && h.queue?.state == .paused)
    }

    @Test func `Three switches within an hour stop it`() {
        h.used = [a: 99, b: 40, c: 20]
        goingOn()
        for next in [b, c, a] {
            h.used[h.active!] = 99
            h.used[next] = 5
            _ = h.subject.step()
            #expect(h.active == next)
            h.pass(minutes: 11)
        }
        h.used[a] = 99
        h.used[b] = 5
        _ = h.subject.step()
        #expect(h.active == a && h.queue?.state == .paused)
        #expect(h.breakLine()?.contains("frequent switching") == true)
    }

    // spectra-scenario: switch-at / Updated in between / Newer takes over, older does not
    @Test func `A newer version takes over the job, an older one leaves it alone`() throws {
        goingOn()
        #expect(h.agent.register() == nil)
        func program() throws -> String? {
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: h.agent.plistURL), format: nil) as? [String: Any]
            return (plist?["ProgramArguments"] as? [String])?.first
        }
        h.program = "/data/versions/0.7.9/cswap-connector"
        h.subject.refreshAgent()
        #expect(try program() == "/data/versions/0.8.0/cswap-connector")
        h.program = "/data/versions/0.10.0/cswap-connector"
        h.subject.refreshAgent()
        #expect(try program() == h.program)
        try FileManager.default.removeItem(at: h.agent.plistURL)
        h.subject.refreshAgent()
        #expect(h.agent.isRegistered)
        #expect(h.subject.change(.stop).exit == .switched)
        h.subject.refreshAgent()
        #expect(!h.agent.isRegistered)
    }
}
