import Foundation
import Testing
@testable import CswapCore

/// launchd has one job for all Claude config folders of a user, so whose it is decides who may touch it.
struct QueueAgentTests {
    let h = QueueHarness()

    /// The same label, with another Claude config folder.
    func otherAgent(_ config: String = "/other") -> QueueAgent {
        QueueAgent(dataRoot: h.data, environment: h.environment.merging(["CLAUDE_CONFIG_DIR": config]) { $1 }, binary: h.program, cswap: "/opt/tools/cswap",
                   launchAgents: h.launchAgents, runner: h.launchctl, uid: 501, sleep: { _ in })
    }

    func plist() throws -> [String: Any] {
        try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: h.agent.plistURL), format: nil) as? [String: Any])
    }

    func isOthers() throws -> Bool { try (plist()["EnvironmentVariables"] as? [String: String])?["CLAUDE_CONFIG_DIR"] == "/other" && h.launchctl.loaded }

    // spectra-scenario: account-queue / A queue in another config folder / Neither used nor removed
    @Test func `The job of another config folder is neither used nor removed`() throws {
        #expect(otherAgent().register() == nil)
        h.set()
        let refused = h.subject.change(.rules(askAt: nil, leaveAt: nil, goOn: true))
        #expect(refused.exit == .agentFailed && refused.line == "nothing was changed: a queue in /other already goes on without an answer, and only one can")
        #expect(h.queue?.rules.goOnWithoutAnswer == false)
        #expect(h.subject.change(.pause).exit == .switched)
        #expect(h.subject.change(.stop).exit == .switched)
        #expect(try isOthers())
        #expect(h.subject.cancel().line == "nothing is registered")
        #expect(try isOthers())
        h.set { $0.rules.goOnWithoutAnswer = true }
        h.program = "/data/versions/0.10.0/cswap-connector"
        h.subject.refreshAgent()
        #expect(try isOthers() && (plist()["ProgramArguments"] as? [String])?.first != h.program)
        h.agent.removeSelf()
        #expect(try isOthers())
    }

    // spectra-scenario: switch-at / Updated in between / The interval stays
    @Test func `A newer version keeps the interval of the switch`() throws {
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 45, dryRun: false)
        #expect(h.subject.register(options).exit == .switched)
        #expect(try plist()["StartInterval"] as? Int == 45)
        h.program = "/data/versions/0.10.0/cswap-connector"
        h.subject.refreshAgent()
        #expect(try plist()["StartInterval"] as? Int == 45 && (plist()["ProgramArguments"] as? [String])?.first == h.program)
    }

    // spectra-scenario: switch-at / Cancel / Only launchd still has it
    @Test func `Cancel ends a job whose file is gone`() throws {
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)
        #expect(h.subject.register(options).exit == .switched)
        try FileManager.default.removeItem(at: h.agent.plistURL)
        try FileManager.default.removeItem(at: h.store.file)
        #expect(h.launchctl.loaded)
        #expect(h.subject.cancel().exit == .switched && !h.launchctl.loaded)
        h.launchctl.loaded = true
        h.launchctl.bootoutWorks = false
        #expect(h.subject.cancel().exit == .agentFailed)
        #expect(h.launchctl.changes.last == ["bootout", "gui/501/com.example.queue-test.queue"])
    }

    @Test func `Cancel leaves a job that launchd has from elsewhere`() {
        for details in ["\tpath = /elsewhere/com.example.queue-test.queue.plist\n",
                        "\tpath = \(h.agent.plistURL.path)\n\tenvironment = {\n\t\tCLAUDE_CONFIG_DIR => /other\n\t}\n"] {
            h.launchctl.loaded = true
            h.launchctl.details = details
            #expect(h.subject.cancel().line == "nothing is registered" && h.launchctl.loaded, "\(details)")
        }
        h.launchctl.details = "\tpath = \(h.agent.plistURL.path)\n"
        #expect(h.subject.cancel().exit == .switched && !h.launchctl.loaded)
    }
}
