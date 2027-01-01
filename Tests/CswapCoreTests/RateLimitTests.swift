import Foundation
import Testing
@testable import CswapCore

struct StopFailureTests {
    let store = PendingStore(root: temporaryDirectory())
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func switchReader() -> Reader {
        reader(auto: .result(0, Fixture.text("dryrun_switch.jsonl"))).0
    }

    func terminalSequence(_ output: String) throws -> String {
        let object = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        return try #require(object["terminalSequence"] as? String)
    }

    // spectra-scenario: switch-proposal / Active account at its limit / No queue, so cswap proposes
    // spec-example: switch-proposal / first and second switch in one session
    @Test func `Switch writes the pending file and notifies`() throws {
        let output = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: switchReader(), store: store, now: now)
        let sequence = try terminalSequence(output)
        #expect(sequence.hasPrefix("\u{1B}]9;"))
        #expect(sequence.hasSuffix("\u{07}"))
        #expect(sequence.contains("b@example.com"))

        let data = try Data(contentsOf: store.pendingURL("s1"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pending = try decoder.decode(PendingProposal.self, from: data)
        #expect(pending.proposed == AccountRef(number: 2, email: "b@example.com"))
        #expect(pending.trigger == "at-limit")
    }

    // spectra-scenario: switch-proposal / Two hooks at the same moment / One of them
    @Test func `Of hooks at the same moment one notifies and one delivers`() async {
        let count = { (values: [String]) in values.filter { !$0.isEmpty }.count }
        let store = store, now = now, reader = switchReader()
        let shown = await withTaskGroup(of: String.self) { group in
            for _ in 0..<12 { group.addTask { StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: reader, store: store, now: now) } }
            return await group.reduce(into: []) { $0.append($1) }
        }
        #expect(count(shown) == 1)
        let told = await withTaskGroup(of: String.self) { group in
            for _ in 0..<12 { group.addTask { PendingHintHook.handle(sessionID: "s1", prompt: "hello", store: store, now: now) } }
            return await group.reduce(into: []) { $0.append($1) }
        }
        #expect(count(told) == 1)
    }

    // spec-example: switch-proposal / first and second switch in one session
    @Test func `Second switch in the same session does not notify`() throws {
        let first = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: switchReader(), store: store, now: now)
        #expect(try terminalSequence(first).contains("b@example.com"))
        #expect(FileManager.default.fileExists(atPath: store.pendingURL("s1").path))
        let later = now.addingTimeInterval(60)
        let second = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: switchReader(), store: store, now: later)
        #expect(second.isEmpty)
        // The second proposal replaced the first one.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let pending = try decoder.decode(PendingProposal.self, from: Data(contentsOf: store.pendingURL("s1")))
        #expect(pending.proposed == AccountRef(number: 2, email: "b@example.com") && pending.trigger == "at-limit" && pending.createdAt == later)

        // Another session still gets its own first notification.
        let other = StopFailureHook.handle(error: "rate_limit", sessionID: "s2", reader: switchReader(), store: store, now: now)
        #expect(!other.isEmpty)
    }

    @Test(arguments: [
        StubRunner.Response.result(2, Fixture.text("dryrun_noswitch.jsonl")),
        StubRunner.Response.result(3, Fixture.text("dryrun_blocked.jsonl")),
        StubRunner.Response.failure(.notFound),
        StubRunner.Response.failure(.timedOut),
    ])
    func `No switch is silent`(response: StubRunner.Response) {
        let (r, _) = reader(auto: response)
        #expect(StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: r, store: store, now: now).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.pendingURL("s1").path))
    }

    @Test func `Other errors never run cswap`() {
        let (r, stub) = reader(auto: .result(0, Fixture.text("dryrun_switch.jsonl")))
        #expect(StopFailureHook.handle(error: "server_error", sessionID: "s1", reader: r, store: store, now: now).isEmpty)
        #expect(stub.calls.isEmpty)
    }

    @Test func `Session ids cannot escape the data directory`() {
        let url = store.pendingURL("../../etc/passwd")
        #expect(url.deletingLastPathComponent().lastPathComponent == "pending")
        #expect(!url.lastPathComponent.contains("/"))
    }
}

struct PendingHintTests {
    let store = PendingStore(root: temporaryDirectory())
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func record(ageMinutes: Double) {
        let (r, _) = reader(auto: .result(0, Fixture.text("dryrun_switch.jsonl")))
        _ = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: r, store: store, now: now.addingTimeInterval(-ageMinutes * 60))
    }

    // spec-example: switch-proposal / a fresh and an expired proposal
    @Test func `Proposal is delivered once`() {
        record(ageMinutes: 2)
        let output = PendingHintHook.handle(sessionID: "s1", store: store, now: now)
        #expect(output.contains("account 2 (b@example.com)"))
        #expect(output.contains("cswap switch 2"))
        #expect(output.contains("cswap run 2"))
        #expect(output.contains(ProposalText.consentSentence))
        #expect(!FileManager.default.fileExists(atPath: store.pendingURL("s1").path))
        #expect(PendingHintHook.handle(sessionID: "s1", store: store, now: now).isEmpty)
    }

    // spec-example: switch-proposal / a fresh and an expired proposal
    @Test func `Expired proposal is discarded`() {
        record(ageMinutes: 45)
        #expect(PendingHintHook.handle(sessionID: "s1", store: store, now: now).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.pendingURL("s1").path))
    }

    @Test func `Proposals of ended sessions are swept after 30 minutes`() throws {
        let fm = FileManager.default
        let (r, _) = reader(auto: .result(0, Fixture.text("dryrun_switch.jsonl")))
        for id in ["ended", "recent"] {
            _ = StopFailureHook.handle(error: "rate_limit", sessionID: id, reader: r, store: store, now: now)
        }
        let markerKept = store.notifiedURL("recent")
        func age(_ url: URL, minutes: Double) throws {
            try fm.setAttributes([.modificationDate: Date().addingTimeInterval(-minutes * 60)], ofItemAtPath: url.path)
        }
        try age(store.pendingURL("ended"), minutes: 31)
        try age(store.notifiedURL("ended"), minutes: 8 * 24 * 60)
        try age(markerKept, minutes: 24 * 60)

        // Any later prompt, in any session, cleans up.
        #expect(PendingHintHook.handle(sessionID: "another", store: store, now: now).isEmpty)
        #expect(!fm.fileExists(atPath: store.pendingURL("ended").path))
        #expect(!fm.fileExists(atPath: store.notifiedURL("ended").path))
        #expect(fm.fileExists(atPath: store.pendingURL("recent").path))
        #expect(fm.fileExists(atPath: markerKept.path))
    }

    @Test func `Pending hint never calls cswap`() {
        // The hook takes no Reader at all; this pins the signature.
        let handle: (String?, String?, PendingStore, QueueHints?, Date) -> String = PendingHintHook.handle
        #expect(handle("none", nil, store, nil, now).isEmpty)
    }
}
