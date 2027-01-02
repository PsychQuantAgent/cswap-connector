import Foundation
import Testing
@testable import CswapCore

extension FakeLogs {
    /// The text Claude Code shows for a limit, with its reset in Taipei time.
    static func limitText(_ limit: String = "weekly", resets: Date, form: String = "MMM d, yyyy 'at' h:mma") -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = taipei
        formatter.dateFormat = form
        formatter.amSymbol = "am"
        formatter.pmSymbol = "pm"
        return "You've hit your \(limit) limit · resets \(formatter.string(from: resets)) (Asia/Taipei)"
    }

    static func limitError(_ text: String, at date: Date, changing change: [String: Any] = [:]) -> String {
        jsonString(["type": "assistant", "timestamp": time(date), "isApiErrorMessage": true, "error": "rate_limit", "apiErrorStatus": 429,
                    "message": ["id": "e", "model": "<synthetic>", "content": [["type": "text", "text": text]],
                                "usage": ["input_tokens": 0, "output_tokens": 0]]].merging(change) { $1 })
    }

    /// Like `write`, as if it happened at `date`.
    func write(_ lines: [String], to path: String = "p/s.jsonl", at date: Date, end: String = "\n") {
        let url = write(lines, to: path, end: end)
        try! FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}

struct LimitErrorTests {
    let logs = FakeLogs()
    let search: LimitErrorSearch
    /// 2026-12-28 09:00 in Taipei.
    let now = start + 3600

    init() { search = LimitErrorSearch(folder: logs.folder) }

    func date(_ text: String) -> Date { AccountsBlock.parseDate(text)! }

    /// What is found when this is the text of an error logged at `now`.
    func found(_ text: String, at logged: Date? = nil) -> LimitErrors? {
        logs.write([FakeLogs.limitError(text, at: logged ?? now)], at: logged ?? now)
        return search.look(since: start, now: logged ?? now)
    }

    // MARK: - Text

    @Test(arguments: [
        ("weekly", "Jan 1, 2027 at 4am", "2027-01-01T04:00:00+08:00"),
        ("weekly", "Dec 30 at 11am", "2026-12-30T11:00:00+08:00"),
        // Over the turn of the year, also when the text leaves the year out.
        ("weekly", "Jan 2 at 12:30pm", "2027-01-02T12:30:00+08:00"),
        ("weekly", "12am", "2026-12-29T00:00:00+08:00"),
        ("weekly", "12pm", "2026-12-28T12:00:00+08:00"),
        ("weekly", "8am", "2026-12-29T08:00:00+08:00"),
        ("session", "8:40pm", "2026-12-28T20:40:00+08:00"),
    ])
    func `Every form of the reset time is read`(limit: String, time: String, expected: String) {
        let errors = found("You've hit your \(limit) limit · resets \(time) (Asia/Taipei)")
        #expect(errors == (limit == "weekly" ? LimitErrors(weekly: [date(expected)]) : LimitErrors(session: [date(expected)])))
    }

    @Test func `The time zone is the one the text names`() {
        #expect(found("You've hit your weekly limit · resets 9pm (America/New_York)") == LimitErrors(weekly: [date("2026-12-27T21:00:00-05:00")]))
    }

    @Test func `A time without a date is the next one after the error, also over New Year`() {
        let logged = date("2026-12-31T23:50:00+08:00")
        #expect(found("You've hit your session limit · resets 2:10am (Asia/Taipei)", at: logged) == LimitErrors(session: [date("2027-01-01T02:10:00+08:00")]))
    }

    @Test func `Advice after the reset time does not matter`() {
        #expect(found("You've hit your weekly limit · resets 12am (Asia/Taipei). Run /usage-credits to continue") == LimitErrors(weekly: [date("2026-12-29T00:00:00+08:00")]))
    }

    @Test(arguments: [
        "You've hit your Fable limit · resets Dec 30 at 11am (Asia/Taipei)",
        "You've hit your Opus limit · resets 12am (Asia/Taipei)",
        "You've hit your weekly limit",
        "You've hit your weekly limit · resets soon (Asia/Taipei)",
        "You've hit your weekly limit · resets 12am (Nowhere/Land)",
        "You've hit your weekly limit · resets 14am (Asia/Taipei)",
        "You've hit your weekly limit · resets Foo 30 at 11am (Asia/Taipei)",
        "He said: You've hit your weekly limit · resets 12am (Asia/Taipei)",
        "API Error: Rate limited",
    ])
    func `Other limits and unknown forms are nothing`(text: String) {
        #expect(found(text) == LimitErrors())
    }

    // MARK: - Records

    @Test func `Only an error record itself counts, not its text in a conversation`() {
        let text = FakeLogs.limitText(resets: now + 7200), error = FakeLogs.limitError(text, at: now)
        let nested = jsonString(["type": "progress", "timestamp": FakeLogs.time(now), "data": try! JSONSerialization.jsonObject(with: Data(error.utf8))])
        let lines = [
            FakeLogs.user(at: now, text), FakeLogs.user(at: now, error), nested,
            FakeLogs.limitError(text, at: now, changing: ["isApiErrorMessage": false]),
            FakeLogs.limitError(text, at: now, changing: ["error": "overloaded"]),
            FakeLogs.limitError(text, at: now, changing: ["apiErrorStatus": 529]),
            FakeLogs.limitError(text, at: now, changing: ["message": ["content": text]]),
            "garbage", "", String(error.prefix(60)),
        ]
        logs.write(lines, at: now)
        #expect(search.look(since: start, now: now) == LimitErrors())
        logs.write([error], at: now)
        #expect(search.look(since: start, now: now) == LimitErrors(weekly: [now + 7200]))
    }

    @Test func `An error from before the account came into use is left out`() {
        logs.write([FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: start - 60)], at: now)
        #expect(search.look(since: start, now: now) == LimitErrors())
    }

    // MARK: - Reading

    @Test func `The first look goes back to when the account came into use, later ones read only what is new`() {
        logs.write([FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: start + 60)], at: start + 60)
        #expect(search.look(since: start, now: now) == LimitErrors(weekly: [now + 7200]))
        #expect(search.look(since: start, now: now + 60) == LimitErrors())
        logs.write([FakeLogs.limitError(FakeLogs.limitText("session", resets: now + 3600), at: now + 90)], at: now + 90)
        #expect(search.look(since: start, now: now + 120) == LimitErrors(session: [now + 3600]))
    }

    @Test func `A line that is still being written is read once it is complete`() {
        let line = FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: now)
        logs.write([String(line.prefix(80))], at: now, end: "")
        #expect(search.look(since: start, now: now) == LimitErrors())
        logs.write([String(line.dropFirst(80))], at: now)
        #expect(search.look(since: start, now: now + 60) == LimitErrors(weekly: [now + 7200]))
    }

    @Test func `A change in the second of the last look is not missed`() {
        #expect(search.look(since: start, now: now) == LimitErrors())
        logs.write([FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: now)], at: now)
        #expect(search.look(since: start, now: now + 60) == LimitErrors(weekly: [now + 7200]))
    }

    @Test func `An error in the middle of a long log is found`() {
        let padding = String(repeating: "x", count: 100_000)
        let error = FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: start + 1000)
        logs.write((0..<120).map { FakeLogs.user(at: start - 6000 + 60 * Double($0), padding) } + [error]
            + (0..<100).map { FakeLogs.user(at: start + 1200 + 10 * Double($0), padding) }, at: now)
        #expect(search.look(since: start, now: now) == LimitErrors(weekly: [now + 7200]))
    }

    /// The search in a long log compares whole seconds.
    @Test func `An error later in the second in which the account came into use is found`() {
        let padding = String(repeating: "x", count: 100_000)
        let error = FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: start + 0.7)
        logs.write((0..<100).map { FakeLogs.user(at: start + 0.001 * Double($0), padding) } + [error]
            + (0..<150).map { FakeLogs.user(at: start + 0.8 + 0.001 * Double($0), padding) }, at: now)
        #expect(search.look(since: start + 0.5, now: now) == LimitErrors(weekly: [now + 7200]))
    }

    /// The clock went back by less than the time between two looks, so the second look cannot see that.
    @Test(arguments: [30.0, 300])
    func `An error is found when the clock was set back between two looks`(seconds: Double) {
        #expect(search.look(since: start, now: now) == LimitErrors())
        let error = FakeLogs.limitError(FakeLogs.limitText(resets: now + 7200), at: now - seconds + 5)
        logs.write([error], at: now - seconds + 5)
        #expect(search.look(since: start, now: now + 1) == LimitErrors(weekly: [now + 7200]))
    }

    @Test func `Logs that cannot be read are not the same as logs without an error`() {
        #expect(LimitErrorSearch(folder: SessionLogFolder(root: "/nonexistent")).look(since: start, now: now) == nil)
    }

    // MARK: - Which account

    /// The account at these percentages; its 5-hour window resets at 12:00, its 7-day window at 14:00.
    func stops(_ errors: LimitErrors, five: Double? = nil, seven: Double?, sevenResets: String = weeklyReset, fiveResets: String = "2026-12-28T12:00:00+08:00") -> Bool {
        let account = accounts(listJSON(active: a, [Row(email: a, five: five, seven: seven, fiveResets: fiveResets, sevenResets: sevenResets)])).first
        return errors.stopped(account, \.sevenDay, now) || errors.stopped(account, \.fiveHour, now)
    }

    @Test func `An error belongs to the account whose window has the same reset`() {
        let week = LimitErrors(weekly: [date(weeklyReset)])
        #expect(stops(week, seven: 100))
        #expect(stops(week, seven: 99))
        #expect(!stops(week, seven: 98.9))
        #expect(!stops(week, seven: 100, sevenResets: "2026-12-29T14:00:00+08:00"))
        #expect(!stops(LimitErrors(), seven: 100))
    }

    @Test func `Each limit is compared with its own window`() {
        let noon = date("2026-12-28T12:00:00+08:00")
        #expect(stops(LimitErrors(session: [noon]), five: 100, seven: 50))
        #expect(!stops(LimitErrors(weekly: [noon]), five: 100, seven: 50))
        // The weekly error is not this account's own if its weekly usage is low.
        #expect(!stops(LimitErrors(weekly: [date(weeklyReset)]), five: 100, seven: 50))
    }

    /// The text is exact to the minute. cswap passes on seconds and fractions, on either side of it.
    @Test func `Seconds and fractions of the reported reset do not matter`() {
        let week = LimitErrors(weekly: [date(weeklyReset)])
        for reported in ["2026-12-28T06:00:00.123456+00:00", "2026-12-28T05:59:59.943648+00:00", "2026-12-28T06:00:59Z"] {
            #expect(stops(week, seven: 100, sevenResets: reported), "\(reported)")
        }
        #expect(!stops(week, seven: 100, sevenResets: "2026-12-28T06:02:00Z"))
    }

    @Test func `An error counts until the reset it names`() {
        let noon = date("2026-12-28T12:00:00+08:00")
        let errors = LimitErrors(weekly: [now + 86400], session: [noon])
        #expect(LimitErrors().merging(errors, now: noon - 1) == errors)
        #expect(errors.merging(errors, now: noon + 120) == LimitErrors(weekly: [now + 86400]))
        #expect(!stops(errors, five: 100, seven: 50, fiveResets: "2026-12-28T17:00:00+08:00"))
    }
}
