import Foundation
import Testing
@testable import CswapCore

/// `cswap_settings` through the built binary, with a fake cswap on PATH.
extension MCPTests {
    static let settingsListOverride = #"{"schemaVersion":1,"error":{"message":"lock busy"}}"#
    static let settingsConfigOverride = #"{"schemaVersion":1,"error":{"message":"bad settings file"}}"#

    var settingsCallLog: URL { dir.appendingPathComponent("settings-calls.log") }

    /// A fake cswap that answers only the two calls `cswap_settings` makes, and logs every call.
    /// An override replaces that call's output and makes it exit 1, as cswap does for handled errors.
    func installFakeCswapForSettings(listOverride: String? = nil, configOverride: String? = nil) throws {
        let list = dir.appendingPathComponent("list.json"), config = dir.appendingPathComponent("config.json")
        try (listOverride ?? Fixture.text("list_policies.json")).write(to: list, atomically: true, encoding: .utf8)
        try (configOverride ?? Fixture.text("config_ok.json")).write(to: config, atomically: true, encoding: .utf8)
        let script = dir.appendingPathComponent("cswap")
        try """
        #!/bin/sh
        echo "$*" >> "\(settingsCallLog.path)"
        case "$*" in
          "list --json") cat "\(list.path)"; exit \(listOverride == nil ? 0 : 1) ;;
          "config list --json") cat "\(config.path)"; exit \(configOverride == nil ? 0 : 1) ;;
          *) echo "unexpected cswap call: $*" >&2; exit 99 ;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    // spec-example: usage-mcp-tools / one threshold set, one account with its own line, one disabled
    @Test func `Settings tool returns the switch settings and account policies`() throws {
        try installFakeCswapForSettings()
        let (out, isError) = try texts(exchange([call(1, "cswap_settings")])[1])
        #expect(!isError)
        try #require(out.count == 2)
        #expect(out[0] == """
        cswap switch settings
        autoswitch.threshold: 80 (set)
        autoswitch.weeklyThreshold: none (default)
        autoswitch.strategy: best (default)
        autoswitch.includeApiKeyAccounts: false (default)
        accounts
        - 1 a@example.com · own threshold 70
        - 2 b@example.com · disabled
        * 3 c@example.com (active) · no settings of its own
        cswap does not report whether auto-switch is running.
        """)

        let object = try #require(JSONSerialization.jsonObject(with: Data(out[1].utf8)) as? [String: Any])
        #expect(Set(object.keys) == ["settings", "accounts"])
        let settings = try #require(object["settings"] as? [[String: Any]])
        #expect(settings.map { $0["key"] as? String } == ["autoswitch.threshold", "autoswitch.weeklyThreshold", "autoswitch.strategy", "autoswitch.includeApiKeyAccounts"])
        #expect(settings.map { $0["isSet"] as? Bool } == [true, false, false, false])
        #expect(settings[0]["value"] as? Double == 80)
        #expect(settings[1]["value"] is NSNull)
        let accounts = try #require(object["accounts"] as? [[String: Any]])
        #expect(accounts.map { $0["number"] as? Int } == [1, 2, 3])
        #expect(accounts.map { $0["email"] as? String } == ["a@example.com", "b@example.com", "c@example.com"])
        #expect(accounts.map { $0["active"] as? Bool } == [false, false, true])
        #expect(accounts.map { $0["disabled"] as? Bool } == [false, true, false])
        #expect(accounts[0]["threshold"] as? Double == 70)
        #expect(accounts[1]["threshold"] is NSNull && accounts[2]["threshold"] is NSNull)

        // Nothing outside autoswitch.*: no settings path, no other key, no unrecognized key.
        for text in out {
            #expect(!text.contains("settings.json") && !text.contains("ui.theme") && !text.contains("treshold"))
        }
        // Two read-only calls and nothing else.
        let calls = try String(contentsOf: settingsCallLog, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(calls == ["config list --json", "list --json"])
    }

    /// `usage-estimate`: the percentages are recorded whenever the account list is read.
    @Test func `Settings tool records the percentages it read, for the estimate`() throws {
        try installFakeCswapForSettings()
        let list = #"{"schemaVersion":1,"accounts":[{"number":1,"email":"a@example.com","active":true,"usageStatus":"ok","usage":{"sevenDay":{"pct":40,"resetsAt":"2099-01-01T00:00:00Z"}}}]}"#
        try list.write(to: dir.appendingPathComponent("list.json"), atomically: true, encoding: .utf8)
        let (_, isError) = try texts(exchange([call(1, "cswap_settings")])[1])
        #expect(!isError)
        let entries = UsageStore(root: dir.appendingPathComponent(".claude/plugins/data/cswap-connector")).readings().entries
        #expect(entries.map(\.id.email) == ["a@example.com"])
        #expect(entries.map(\.sevenDay?.pct) == [40])
    }

    // spec-example: usage-mcp-tools / settings tool with one failing call
    @Test(arguments: [
        (MCPTests.settingsListOverride, nil, "cswap-connector: cswap error: lock busy"),
        (nil, MCPTests.settingsConfigOverride, "cswap-connector: cswap error: bad settings file"),
    ] as [(String?, String?, String)])
    func `Settings tool returns one failure and no data when either call fails`(list: String?, config: String?, message: String) throws {
        try installFakeCswapForSettings(listOverride: list, configOverride: config)
        let responses = try exchange([call(1, "cswap_settings"), ["jsonrpc": "2.0", "id": 2, "method": "tools/list"]])
        let (out, isError) = try texts(responses[1])
        #expect(isError)
        #expect(out == [message])
        #expect(responses[2]?["result"] != nil)
        // A failed first call ends the tool: the second call is not made.
        let calls = try String(contentsOf: settingsCallLog, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(calls == (config == nil ? ["config list --json", "list --json"] : ["config list --json"]))
    }
}
