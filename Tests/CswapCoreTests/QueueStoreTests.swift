import Foundation
import Testing
@testable import CswapCore

struct QueueStoreTests {
    let h = QueueHarness()

    func mode(_ url: URL) throws -> Int { try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) }

    // spectra-scenario: account-queue / Who can read it / The modes
    @Test func `Only the user of the Mac can read the files`() throws {
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
        #expect(h.subject.change(.set([a, b], once: false)).exit == .switched)
        #expect(h.subject.answer(b).exit == .switched)
        #expect(try mode(h.store.folder) == 0o700)
        for file in [h.store.file, h.store.history, h.store.nextLook] { #expect(try mode(file) == 0o600, "\(file.lastPathComponent)") }
    }

    // spectra-scenario: account-queue / Several processes at once / Eight changes at once
    @Test func `Eight changes at once are all stored`() throws {
        h.set([a, b])
        let store = h.store
        DispatchQueue.concurrentPerform(iterations: 8) { number in
            store.withLock(waiting: 20) {
                var queue = store.queue!
                queue.accounts.append(Queue.Entry(AccountID("n\(number)@example.com")))
                Thread.sleep(forTimeInterval: 0.01)
                store.save(queue)
            }
        }
        #expect(Set(try #require(h.queue).emails) == Set([a, b] + (0..<8).map { "n\($0)@example.com" }))
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path).allSatisfy { !$0.hasSuffix(".new") })
    }

    // spectra-scenario: account-queue / A broken file / Told once
    @Test func `A file that is cut off is told once and stays as it is`() throws {
        h.set()
        let whole = try Data(contentsOf: h.store.file)
        let cut = whole.prefix(whole.count / 2)
        try cut.write(to: h.store.file)
        h.pass(minutes: 11)
        let lines = ["s1", "s2", "s3"].map { h.breakLine($0) }
        #expect(lines[0]?.contains("is damaged") == true && lines[0]?.contains("Nothing is switched") == true)
        #expect(lines[1] == nil && lines[2] == nil)
        #expect(h.subject.answer(b).exit == .cannotRead)
        #expect(h.subject.change(.pause).exit == .cannotRead)
        #expect(h.subject.step())
        #expect(try Data(contentsOf: h.store.file) == cut)
        #expect(h.switches.isEmpty)
    }

    @Test func `A file of a newer version is not touched, and stop sets it aside`() throws {
        h.set()
        let text = try String(contentsOf: h.store.file, encoding: .utf8).replacingOccurrences(of: "\"format\" : 1", with: "\"format\" : \(Queue.currentFormat + 1)")
        try text.write(to: h.store.file, atomically: true, encoding: .utf8)
        #expect(h.subject.show().text.contains("written by a newer version"))
        #expect(h.subject.change(.set([a, b], once: false)).exit == .cannotRead)

        let outcome = h.subject.change(.stop)
        #expect(outcome.exit == .switched)
        let aside = try #require(FileManager.default.contentsOfDirectory(at: h.store.folder, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("queue-unreadable-") })
        #expect(try String(contentsOf: aside, encoding: .utf8) == text)
        #expect(h.store.read() == .none)
        #expect(h.subject.change(.set([a, b], once: false)).exit == .switched)
    }

    @Test func `Everything comes back from the file`() {
        h.set([a, b, c]) { queue in
            queue.rules = .init(askAt: 70, leaveAt: 100, goOnWithoutAnswer: true)
            queue.accounts[1].asked = ["2 days"]
            queue.switches = [start - 60]
            queue.question = .init(at: start, to: AccountID(b), text: "?")
        }
        let queue = h.queue
        #expect(queue?.rules.leaveAt == 100 && queue?.accounts[1].asked == ["2 days"] && queue?.switches == [start - 60] && queue?.question?.to.stored == b)
        #expect(queue?.revision == 1)
    }

    @Test func `CLAUDE_CONFIG_DIR moves the folder`() {
        #expect(QueueStore(environment: ["HOME": "/h"]).file.path == "/h/.claude/.cswap/queue.json")
        #expect(QueueStore(environment: ["HOME": "/h", "CLAUDE_CONFIG_DIR": "/other"]).file.path == "/other/.cswap/queue.json")
        #expect(QueueStore(environment: ["HOME": "/h", "CLAUDE_CONFIG_DIR": ""]).file.path == "/h/.claude/.cswap/queue.json")
    }

    @Test func `A queue that cannot be stored is not a change`() throws {
        h.set([a, b])
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: h.store.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: h.store.folder.path) }
        #expect(h.subject.change(.pause).exit == .agentFailed)
        // The attempt could not be written down, so it is not made.
        #expect(h.subject.answer(b).exit == .agentFailed)
        #expect(h.switches.isEmpty)
    }
}
