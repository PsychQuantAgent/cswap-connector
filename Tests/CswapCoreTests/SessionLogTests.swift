import Foundation
import Testing
@testable import CswapCore

/// Builds session logs in the shape Claude Code writes.
struct FakeLogs {
    let root = temporaryDirectory()
    var folder: SessionLogFolder { SessionLogFolder(root: root.path) }

    static func time(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func user(at date: Date, _ text: String = "hello") -> String {
        jsonString(["type": "user", "message": ["role": "user", "content": text], "timestamp": time(date)])
    }

    /// One answer of a dollar: 50,000 output tokens of Opus 5.6.
    static func answer(_ id: String, at date: Date, output: Int = 50_000, model: String = "claude-opus-5-6", speed: String = "standard") -> String {
        jsonString(["type": "assistant", "timestamp": time(date), "message": [
            "id": id, "model": model, "content": [["type": "text", "text": "secret reply"]],
            "usage": ["input_tokens": 0, "output_tokens": output, "speed": speed],
        ]])
    }

    @discardableResult
    func write(_ lines: [String], to path: String, end: String = "\n") -> URL {
        let url = root.appendingPathComponent(path)
        try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data((lines.joined(separator: "\n") + end).utf8)
        if let file = try? FileHandle(forWritingTo: url) {
            _ = try! file.seekToEnd()
            try! file.write(contentsOf: data)
            try! file.close()
        } else {
            try! data.write(to: url)
        }
        return url
    }
}

struct TokenUnitsTests {
    func units(_ model: String, _ json: String) throws -> Double? {
        TokenUnits.units(model: model, try JSONDecoder().decode(TokenCounts.self, from: Data(json.utf8)))
    }

    @Test func `Units are the API price in dollars`() throws {
        let tokens = #"{"input_tokens":100000,"output_tokens":100000,"cache_read_input_tokens":1000000,"cache_creation_input_tokens":200000,"cache_creation":{"ephemeral_1h_input_tokens":100000,"ephemeral_5m_input_tokens":100000}}"#
        // Input 0.4, output 2, read 0.2, written for 5 minutes 0.5 and for an hour 0.8.
        #expect(abs(try #require(try units("claude-opus-5-6", tokens)) - 3.9) < 1e-9)
    }

    @Test func `A model that is not listed gets a price`() throws {
        #expect(TokenUnits.price(of: "claude-opus-7") == TokenUnits.price(of: "claude-opus-5"))
        #expect(TokenUnits.price(of: "claude-new").input > 0)
        #expect(TokenUnits.price(of: "claude-fable-5-2") != TokenUnits.price(of: "claude-fable-5"))
    }

    @Test func `A long prompt to Haiku 5.5 costs more`() throws {
        let short = try #require(try units("claude-haiku-5-5", #"{"input_tokens":100000}"#))
        let long = try #require(try units("claude-haiku-5-5", #"{"input_tokens":200000}"#))
        #expect(abs(long / short - 10) < 1e-9)
    }

    @Test func `Fast mode and Claude Code's own messages do not count`() throws {
        #expect(try units("claude-opus-5-5", #"{"output_tokens":5,"speed":"fast"}"#) == nil)
        #expect(try units("<synthetic>", #"{"output_tokens":5}"#) == nil)
    }
}

struct SessionLogTests {
    let logs = FakeLogs()
    let store = UsageStore(root: temporaryDirectory())
    /// The files' change times are real, so the clock is too.
    let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))

    func used(_ log: UsageLog?) -> Double { ((log?.minutes.values.reduce(0, +) ?? 0) * 1e6).rounded() / 1e6 }

    /// Where the next read of each file starts.
    var readUpTo: [Int]? {
        let data = try? Data(contentsOf: store.root.appendingPathComponent("usage-log-position.plist"))
        return data.flatMap { try? PropertyListDecoder().decode(UsageLogPosition.self, from: $0) }?.fileTable.values.map { Int($0.offset) }
    }

    func update(_ later: TimeInterval = 0, longest: TimeInterval = 60) -> UsageLog? {
        store.update(from: logs.folder, now: now + later, longest: longest)
        return store.log()
    }

    @Test func `A request is counted at the time it was sent`() {
        logs.write([FakeLogs.user(at: now - 1200), FakeLogs.answer("m1", at: now - 1000)], to: "p/s.jsonl")
        let log = update()
        #expect(log?.minutes == [Int((now - 1200).timeIntervalSince1970 / 60): 1])
        #expect(log?.until == now)
    }

    @Test func `An answer long after the record before it counts at its own time`() {
        logs.write([FakeLogs.user(at: now - 7200), FakeLogs.answer("m1", at: now - 1000)], to: "p/s.jsonl")
        #expect(update()?.minutes.keys.first == Int((now - 1000).timeIntervalSince1970 / 60))
    }

    @Test func `Copies in resumed sessions and subagent files count once`() {
        let answer = FakeLogs.answer("m1", at: now - 600)
        logs.write([answer, answer], to: "p/s.jsonl")
        logs.write([answer, FakeLogs.answer("m2", at: now - 500)], to: "p/t.jsonl")
        logs.write([FakeLogs.answer("m3", at: now - 400)], to: "p/s/subagents/agent-1.jsonl")
        #expect(used(update()) == 3)
        logs.write([answer], to: "q/u.jsonl")
        #expect(used(update(60)) == 3)
    }

    @Test func `Only what was added is read, and an unfinished line waits`() {
        let last = FakeLogs.answer("m2", at: now - 300)
        logs.write([FakeLogs.answer("m1", at: now - 600)], to: "p/s.jsonl")
        logs.write([String(last.prefix(40))], to: "p/s.jsonl", end: "")
        #expect(used(update()) == 1)
        #expect(readUpTo == [FakeLogs.answer("m1", at: now - 600).utf8.count + 1])
        logs.write([String(last.dropFirst(40))], to: "p/s.jsonl")
        #expect(used(update(60)) == 2)
        #expect(used(update(120)) == 2)
    }

    @Test func `Text that looks like a record is not one`() {
        let fake = FakeLogs.answer("fake", at: now - 100)
        let nested = jsonString(["type": "progress", "timestamp": FakeLogs.time(now - 100),
                                 "data": try! JSONSerialization.jsonObject(with: Data(fake.utf8))])
        logs.write([FakeLogs.user(at: now - 200, fake), nested, "garbage", "", #"{"type":"assistant","usage":{"#], to: "p/s.jsonl")
        #expect(used(update()) == 0)
    }

    @Test func `Older use and other files are left out`() throws {
        logs.write([FakeLogs.answer("m1", at: now - 3 * 86400), FakeLogs.answer("m2", at: now - 600)], to: "p/s.jsonl")
        logs.write([FakeLogs.answer("m3", at: now - 600)], to: "p/notes.txt")
        #expect(used(update()) == 1)
    }

    @Test func `The start of a long log is skipped without missing recent use`() {
        let padding = String(repeating: "x", count: 100_000)
        // 200 records of 100 kB, one each half hour: the last 96 are within 48 hours.
        let lines = (0..<200).flatMap { index -> [String] in
            let date = now - 1800 * Double(200 - index) + 60
            return [FakeLogs.user(at: date, padding), FakeLogs.answer("m\(index)", at: date + 1)]
        }
        let url = logs.write(lines, to: "p/s.jsonl")
        #expect(used(update()) == 96)
        let file = open(url.path, O_RDONLY)
        defer { close(file) }
        #expect(SessionLogReader.offset(in: file, size: 20_000_000, of: (now - 3600).timeIntervalSince1970) > 10_000_000)
    }

    @Test func `A line longer than the buffer is read`() {
        logs.write([FakeLogs.user(at: now - 100, String(repeating: "y", count: 9 << 20)), FakeLogs.answer("m1", at: now - 90)], to: "p/s.jsonl")
        #expect(used(update()) == 1)
    }

    @Test func `A read that runs out of time goes on later and gives no pace before`() {
        logs.write([FakeLogs.answer("m1", at: now - 600)], to: "p/s.jsonl")
        let first = update(longest: 0)
        #expect(first?.until == nil && first?.pace == nil)
        let second = update(60)
        #expect(used(second) == 1)
        #expect(second?.pace != nil)
    }

    @Test func `After a long pause the use starts over and the calibration stays`() {
        logs.write([FakeLogs.answer("m1", at: now - 600)], to: "p/s.jsonl")
        var log = UsageLog().starting(at: now - 5 * 86400)
        log.add(7, at: (now - 5 * 86400).timeIntervalSince1970)
        log = log.complete(until: now - 4 * 86400).with(calibration: ["x": 2])
        try! JSONEncoder().encode(log).write(to: store.root.appendingPathComponent("usage-log.json"))
        let next = update()
        #expect(used(next) == 1)
        #expect(next?.calibration == ["x": 2])
        #expect(next?.since == now - UsageLog.firstRead)
    }

    @Test func `Without logs there is no result`() {
        store.update(from: SessionLogFolder(root: "/nonexistent"), now: now)
        #expect(store.log() == nil)
    }

    @Test func `Nothing but times and numbers is stored`() throws {
        logs.write([FakeLogs.user(at: now - 100, "secret prompt"), FakeLogs.answer("m1", at: now - 90)], to: "-secret-project/s.jsonl")
        _ = update()
        for name in try FileManager.default.contentsOfDirectory(atPath: store.root.path) {
            let data = try Data(contentsOf: store.root.appendingPathComponent(name))
            for text in ["secret", "opus", "m1", ".jsonl"] { #expect(data.range(of: Data(text.utf8)) == nil, "\(text) in \(name)") }
        }
    }

    @Test func `The folder follows CLAUDE_CONFIG_DIR`() {
        #expect(SessionLogFolder.standard(environment: ["CLAUDE_CONFIG_DIR": "/config"]).root == "/config/projects")
        #expect(SessionLogFolder.standard(environment: ["HOME": "/home"]).root == "/home/.claude/projects")
    }
}
