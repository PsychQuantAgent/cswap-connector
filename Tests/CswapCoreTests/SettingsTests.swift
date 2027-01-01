import Foundation
import Testing
@testable import CswapCore

/// The reader's third invocation, `cswap config list --json`, and the
/// per-account settings in `cswap list --json`.
struct SettingsTests {
    // spec-example: cswap-reader / mixed value types
    @Test func `Only autoswitch settings are returned, with their values unchanged`() throws {
        let (r, stub) = settingsReader(.result(0, Fixture.text("config_ok.json")))
        let settings = try r.settings().get()
        #expect(settings == [
            SwitchSetting(key: "autoswitch.threshold", value: .integer(80), isSet: true),
            SwitchSetting(key: "autoswitch.weeklyThreshold", value: .null, isSet: false),
            SwitchSetting(key: "autoswitch.strategy", value: .string("best"), isSet: false),
            SwitchSetting(key: "autoswitch.includeApiKeyAccounts", value: .bool(false), isSet: false),
        ])
        #expect(stub.calls == [["config", "list", "--json"]])
    }

    // spec-example: cswap-reader / settings failures
    @Test(arguments: [
        (#"{"schemaVersion":1}"#, Int32(0), "cswap error: output had no settings"),
        (#"{"schemaVersion":2,"settings":[]}"#, Int32(0), "unsupported cswap JSON schemaVersion 2; update cswap-connector"),
        (#"{"schemaVersion":1,"error":{"message":"bad settings file"}}"#, Int32(1), "cswap error: bad settings file"),
        ("", Int32(2), "cswap error: exit code 2"),
        // Not in the spec's table: a version that is not an integer reaches the version check here too (#4).
        (#"{"schemaVersion":2.5,"settings":[]}"#, Int32(0), "unsupported cswap JSON schemaVersion 2.5; update cswap-connector"),
        (#"{"schemaVersion":"1","settings":[]}"#, Int32(0), "unsupported cswap JSON schemaVersion \"1\"; update cswap-connector"),
    ])
    func `Each settings failure maps to its message`(output: String, code: Int32, message: String) {
        let (r, _) = settingsReader(.result(code, output))
        guard case .failure(let failure) = r.settings() else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.message == message)
    }

    @Test func `A setting of a type cswap does not use today is passed on`() throws {
        let output = #"{"schemaVersion":1,"settings":[{"key":"autoswitch.model","value":["Fable",{"n":99.9}],"isSet":true}]}"#
        let (r, _) = settingsReader(.result(0, output))
        let setting = try #require(r.settings().get().first)
        #expect(setting.value == .array([.string("Fable"), .object(["n": .number(99.9)])]))
        #expect(SettingsBlock.render([setting], accounts: []).contains(#"autoswitch.model: ["Fable",{"n":99.9}] (set)"#))
    }

    // spec-example: cswap-reader / numbers and unreadable values
    @Test func `Numbers stay exact, and one that cannot be read does not fail the report`() throws {
        let output = #"{"schemaVersion":1,"settings":[{"key":"autoswitch.a","value":9007199254740993,"isSet":true},{"key":"autoswitch.b","value":99.9,"isSet":true},{"key":"autoswitch.c","value":1e300,"isSet":true},{"key":"autoswitch.d","value":1e400,"isSet":true}]}"#
        let (r, _) = settingsReader(.result(0, output))
        let settings = try r.settings().get()
        #expect(settings.map(\.value.text) == ["9007199254740993", "99.9", "1e+300", "(unreadable)"])
        #expect(SettingsBlock.json(settings, accounts: []).contains(#"{"isSet":true,"key":"autoswitch.a","value":9007199254740993}"#))
    }

    // spec-example: cswap-reader / rows outside autoswitch
    @Test func `A row outside autoswitch is skipped before its value is read`() throws {
        let output = #"{"schemaVersion":1,"settings":[{"key":"ui.example","value":1e400},{"key":7},5,{"key":"autoswitch.threshold","value":80,"isSet":true}]}"#
        let (r, _) = settingsReader(.result(0, output))
        #expect(try r.settings().get() == [SwitchSetting(key: "autoswitch.threshold", value: .integer(80), isSet: true)])
    }

    // spec-example: usage-mcp-tools / a line break in a setting
    @Test func `A line break in a value stays on one line in the text and unchanged in the JSON`() throws {
        let config = #"{"schemaVersion":1,"settings":[{"key":"autoswitch.model","value":"Fable\nSonnet","isSet":true}]}"#
        let list = #"{"schemaVersion":1,"accounts":[{"number":1,"email":"a\u2028b@example.com"}]}"#
        let settings = try settingsReader(.result(0, config)).0.settings().get()
        let accounts = try reader(list: .result(0, list)).0.accounts().get()
        let lines = SettingsBlock.render(settings, accounts: accounts).split(whereSeparator: \.isNewline)
        #expect(lines == [
            "cswap switch settings",
            #"autoswitch.model: Fable\u000aSonnet (set)"#,
            "accounts",
            "- 1 a b@example.com · no settings of its own",
            "cswap does not report whether auto-switch is running.",
        ])
        #expect(SettingsBlock.json(settings, accounts: accounts).contains(#""value":"Fable\nSonnet""#))
    }

    // spec-example: cswap-reader / unexpected types on an account
    @Test func `An account setting of an unexpected type does not fail the account list`() throws {
        let list = #"{"schemaVersion":1,"accounts":[{"number":1,"email":"a@example.com","threshold":"70"},{"number":2,"email":"b@example.com","disabled":"yes"}]}"#
        let (r, _) = reader(list: .result(0, list))
        let accounts = try r.accounts().get()
        #expect(accounts.map(\.threshold) == [.string("70"), nil])
        #expect(accounts.map(\.isDisabled) == [false, false])
        #expect(AccountsBlock().render(accounts).split(separator: "\n").count == 3)
    }

    // spec-example: cswap-reader / three accounts
    @Test func `Accounts carry only the settings cswap reports for them`() throws {
        let (r, _) = reader(list: .result(0, Fixture.text("list_policies.json")))
        let accounts = try r.accounts().get()
        #expect(accounts.map(\.threshold) == [.integer(70), nil, nil])
        #expect(accounts.map(\.isDisabled) == [false, true, false])
    }

    @Test func `An account with a threshold that is also disabled shows both`() throws {
        let list = #"{"schemaVersion":1,"accounts":[{"number":4,"email":"d@example.com","threshold":99.9,"disabled":true}]}"#
        let (r, _) = reader(list: .result(0, list))
        let text = SettingsBlock.render([], accounts: try r.accounts().get())
        #expect(text.contains("- 4 d@example.com · own threshold 99.9 · disabled"))
    }

    // spectra-scenario: cswap-reader / Only the switch settings are returned / Large integers
    // spectra-scenario: usage-mcp-tools / Settings and account policies are listed / Values in a list and large values
    @Test func `Large integers stay exact, and every control character is visible`() throws {
        let json = #"{"schemaVersion":1,"settings":[{"key":"autoswitch.a","value":18446744073709551615,"isSet":true},{"key":"autoswitch.b","value":["x\n\u2028y"],"isSet":true},{"key":"autoswitch.c","value":"\udb40\udc01","isSet":true}]}"#
        let settings = try settingsReader(.result(0, json)).0.settings().get()
        #expect(settings.first?.value == .unsigned(.max))
        let lines = SettingsBlock.render(settings, accounts: []).split(separator: "\n").map(String.init)
        #expect(lines[1...3] == ["autoswitch.a: 18446744073709551615 (set)", #"autoswitch.b: ["x\n\u2028y"] (set)"#, #"autoswitch.c: \udb40\udc01 (set)"#], "\(lines)")
        #expect(SettingsBlock.json(settings, accounts: []).contains("18446744073709551615"))
    }

    private func settingsReader(_ response: StubRunner.Response) -> (Reader, StubRunner) {
        let stub = StubRunner(["config": response])
        return (Reader(runner: stub, platformSupported: true), stub)
    }
}
