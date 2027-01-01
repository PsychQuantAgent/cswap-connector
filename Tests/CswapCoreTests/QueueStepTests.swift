import Foundation
import Testing
@testable import CswapCore

/// A queue that the user set to go on without an answer.
struct QueueStepTests {
    let h = QueueHarness()

    func goingOn(_ emails: [String] = [a, b, c], _ change: (inout Queue) -> Void = { _ in }) {
        h.set(emails) { $0.rules.goOnWithoutAnswer = true; change(&$0) }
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
    @Test func `Quota that expires is a question and never a switch`() {
        h.used[a] = 97
        h.resets[b] = start + 20 * 3600
        goingOn()
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty)
        #expect(h.breakLine()?.contains("Without an answer the queue switches by itself at 98%.") == true)
    }

    // spectra-scenario: account-queue / No answer / The background look of a queue that waits
    @Test func `A queue that waits is never switched by a look`() {
        h.used[a] = 100
        h.set()
        #expect(h.subject.step())
        #expect(h.switches.isEmpty && h.reads == 0)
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

    // spectra-scenario: account-queue / A queue that waits / Registered only while it goes on
    @Test func `launchd knows the queue only while it goes on`() throws {
        h.set()
        #expect(!h.agent.isRegistered)
        #expect(h.subject.change(.rules(askAt: nil, leaveAt: nil, goOn: true)).exit == .switched)
        #expect(h.agent.isRegistered && h.launchctl.loaded)
        let plist = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: h.agent.plistURL), format: nil) as? [String: Any])
        #expect(plist["ProgramArguments"] as? [String] == [h.program, "queue-step"])
        #expect(plist["StartInterval"] as? Int == 60)
        #expect(plist["KeepAlive"] == nil && plist["RunAtLoad"] == nil)
        // On a busy Mac, `Background` made `cswap list` take 12 seconds instead of half a second, so every look timed out.
        #expect(plist["ProcessType"] == nil)
        #expect(h.subject.change(.rules(askAt: nil, leaveAt: nil, goOn: false)).exit == .switched)
        #expect(!h.agent.isRegistered && !h.launchctl.loaded)
    }

    @Test func `Without launchd the queue does not go on`() {
        h.set()
        h.launchctl.bootstrapExit = 5
        let outcome = h.subject.change(.rules(askAt: nil, leaveAt: nil, goOn: true))
        #expect(outcome.exit == .agentFailed && outcome.line.hasPrefix("nothing was changed: launchd did not accept"))
        #expect(h.queue?.rules.goOnWithoutAnswer == false && !h.agent.isRegistered)
    }

    @Test func `When launchd does not confirm the end, the change holds and the answer says so`() {
        h.set()
        _ = h.subject.change(.rules(askAt: nil, leaveAt: nil, goOn: true))
        h.launchctl.bootoutWorks = false
        let outcome = h.subject.change(.rules(askAt: nil, leaveAt: nil, goOn: false))
        #expect(outcome.exit == .agentFailed && outcome.line.contains(QueueAgent.notStopped))
        #expect(h.queue?.rules.goOnWithoutAnswer == false)
        // The job starts once more, switches nothing and ends itself.
        #expect(h.subject.step())
    }

    @Test func `A paused queue switches nothing and keeps its job for the time after`() {
        h.used[a] = 99
        goingOn { $0.stop("x", start) }
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty)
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
        h.set()
        try FileManager.default.removeItem(at: h.agent.plistURL)
        h.subject.refreshAgent()
        #expect(!h.agent.isRegistered)
    }
}
