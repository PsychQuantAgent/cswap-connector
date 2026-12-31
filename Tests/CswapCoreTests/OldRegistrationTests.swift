import Foundation
import Testing
@testable import CswapCore

/// What 0.7.0 registered goes on with its own program, and only that program knows its files.
struct OldRegistrationTests {
    let h = QueueHarness()

    /// A LaunchAgent of 0.7.0 with this program.
    func register(_ program: URL, exists: Bool = true) throws {
        if exists {
            try FileManager.default.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: program)
        }
        try FileManager.default.createDirectory(at: h.launchAgents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["Label": "x", "ProgramArguments": [program.path, "switch-at", "--registered"]], format: .xml, options: 0)
            .write(to: h.old.plistURL)
    }

    var installed: URL { h.data.appendingPathComponent("versions/0.7.0/cswap-connector") }

    // spectra-scenario: switch-at / Updated while a plan runs / Its own program answers
    @Test func `Its own program answers, and no queue is set`() throws {
        try register(installed)
        h.oldProgram = StubRunner(["switch-at": .result(0, "registered and running: a plan of 3 accounts\n"), "print": .result(Launchctl.notFound, "")])
        #expect(h.subject.status() == "registered and running: a plan of 3 accounts")
        #expect(h.oldProgram.calls == [["switch-at", "--status"]])
        for outcome in [h.subject.change(.set([a, b], once: false)),
                        h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false))] {
            #expect(outcome.exit == .agentFailed && outcome.line.contains("older version"))
        }
        #expect(h.store.read() == .none)
        #expect(h.subject.show().text.contains("older version"))

        #expect(h.subject.cancel().exit == .switched)
        #expect(h.oldProgram.calls.last == ["switch-at", "--cancel"])
        // The program removes its own file, so nothing else does.
        #expect(FileManager.default.fileExists(atPath: h.old.plistURL.path))
        try FileManager.default.removeItem(at: h.old.plistURL)
        #expect(h.subject.change(.set([a, b], once: false)).exit == .switched)
    }

    // spectra-scenario: switch-at / Updated while a plan runs / A program elsewhere is not run
    @Test func `A program outside the plugin's data is not started`() throws {
        try register(h.root.appendingPathComponent("elsewhere/cswap-connector"))
        #expect(h.subject.status().contains("cannot be read"))
        #expect(h.oldProgram.calls.isEmpty)
        // Also not through a link.
        let link = h.data.appendingPathComponent("versions/0.7.0")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: h.root.appendingPathComponent("elsewhere"))
        try register(link.appendingPathComponent("cswap-connector"), exists: false)
        #expect(h.subject.status().contains("cannot be read"))
        #expect(h.oldProgram.calls.isEmpty)
    }

    @Test func `A program that is gone can still be cancelled`() throws {
        try register(installed, exists: false)
        h.oldProgram = StubRunner(["bootout": .result(0, ""), "print": .result(Launchctl.notFound, "")])
        #expect(h.subject.status().contains("cannot be read"))
        #expect(h.subject.cancel().exit == .switched)
        #expect(!FileManager.default.fileExists(atPath: h.old.plistURL.path))
    }

    // spectra-scenario: switch-at / launchd does not confirm / The file stays
    @Test func `A job that launchd still has is not called gone`() throws {
        try register(installed, exists: false)
        h.oldProgram = StubRunner(["bootout": .result(5, ""), "print": .result(0, "")])
        for _ in 1...2 {
            #expect(h.subject.cancel().exit == .agentFailed)
            #expect(FileManager.default.fileExists(atPath: h.old.plistURL.path))
        }
    }

    // MARK: - Without its file

    let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)

    // spectra-scenario: switch-at / Only launchd still has the old job / Shown, refused and ended
    @Test func `A job without its file is shown, refuses others and is ended`() {
        h.oldProgram = StubRunner(["print": .result(0, "state = running"), "bootout": .result(0, "")])
        #expect(h.subject.status().contains("older version"))
        for outcome in [h.subject.change(.set([a, b], once: false)), h.subject.register(options)] {
            #expect(outcome.exit == .agentFailed && outcome.line.contains("older version"))
        }
        #expect(h.store.read() == .none && !h.agent.isRegistered)
        h.oldProgram.answers("bootout") { $0["print"] = .result(Launchctl.notFound, "") }
        let outcome = h.subject.cancel()
        #expect(outcome.exit == .switched && outcome.line.contains("cancelled"))
        #expect(h.subject.status() == "nothing is registered" && h.subject.cancel().line == "nothing is registered")
    }

    // spectra-scenario: switch-at / Only launchd still has the old job / The old program said to run it again
    @Test func `The second cancel ends what the old program left`() throws {
        try register(installed)
        h.oldProgram = StubRunner(["switch-at": .result(9, "launchd did not confirm it; run --cancel again"), "print": .result(0, ""), "bootout": .result(0, "")])
        let file = h.old.plistURL
        h.oldProgram.answers("switch-at") { _ in unlink(file.path) }
        h.oldProgram.answers("bootout") { $0["print"] = .result(Launchctl.notFound, "") }
        #expect(h.subject.cancel().exit == .agentFailed)
        #expect(h.subject.cancel().exit == .switched)
        #expect(h.oldProgram.calls.contains(["bootout", "gui/501/com.example.queue-test"]))
    }

    // spectra-scenario: switch-at / launchd cannot be asked / Not known
    @Test func `When launchd does not answer, nothing is called gone`() {
        for response in [StubRunner.Response.failure(.timedOut), .result(1, "")] {
            h.oldProgram = StubRunner(["print": response, "bootout": response])
            for (text, exit) in [(h.subject.status(), nil), (h.subject.cancel().line, h.subject.cancel().exit), (h.subject.change(.set([a, b], once: false)).line, h.subject.change(.set([a, b], once: false)).exit)] {
                #expect(!text.contains("nothing is registered") && text.contains("launchd does not say"), "\(text)")
                if let exit { #expect(exit == .agentFailed) }
            }
        }
    }

    /// A switch of this version beside it is still shown and ended.
    @Test func `The own switch is shown and ended all the same`() {
        #expect(h.subject.register(options).exit == .switched)
        h.oldProgram = StubRunner(["print": .failure(.timedOut), "bootout": .failure(.timedOut)])
        #expect(h.subject.status().hasPrefix("registered: from \(a) to \(b)") && h.subject.status().contains("launchd does not say"))
        let outcome = h.subject.cancel()
        #expect(outcome.exit == .agentFailed && outcome.line.hasPrefix("cancelled: from \(a) to \(b)"))
        #expect(!h.agent.isRegistered && h.queue?.state == .ended)
    }
}
