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
        h.oldProgram = StubRunner(["switch-at": .result(0, "registered and running: a plan of 3 accounts\n")])
        #expect(h.subject.status() == "registered and running: a plan of 3 accounts")
        #expect(h.oldProgram.calls == [["switch-at", "--status"]])
        for outcome in [h.subject.change(.set([a, b], once: false)),
                        h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false), h.list)] {
            #expect(outcome.exit == .agentFailed && outcome.line.contains("older version"))
        }
        #expect(h.store.read() == .none)
        #expect(h.subject.show().text.contains("older version"))

        #expect(h.subject.cancel().exit == .switched)
        #expect(h.oldProgram.calls.last == ["switch-at", "--cancel"])
        // The program removes its own file, so nothing else does.
        #expect(h.old.exists)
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
        h.oldProgram = StubRunner(["bootout": .result(0, ""), "print": .result(QueueAgent.notFound, "")])
        #expect(h.subject.status().contains("cannot be read"))
        #expect(h.subject.cancel().exit == .switched)
        #expect(!h.old.exists)
    }

    @Test func `A job that launchd still has is not called gone`() throws {
        try register(installed, exists: false)
        h.oldProgram = StubRunner(["bootout": .result(5, ""), "print": .result(0, "")])
        #expect(h.subject.cancel().exit == .agentFailed)
    }
}
