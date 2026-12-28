import Foundation
import Testing
@testable import CswapCore

/// Each version of the plugin has its own program (#22). `wrapper-0.6.0.sh` is the wrapper of the
/// release v0.6.0, unchanged: open sessions still run it, and it writes to `bin/`.
extension WrapperInstallTests {
    /// A plugin of another version, whose program prints its version.
    func otherPlugin(_ version: String, wrapper: URL? = nil) throws -> URL {
        let files = FileManager.default
        for dir in ["plugin-\(version)/bin", "plugin-\(version)/.claude-plugin", "release-\(version)"] {
            try files.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        let script = root.appendingPathComponent("plugin-\(version)/bin/cswap-connector-wrapper.sh")
        try files.copyItem(at: wrapper ?? WrapperTests.plugin.appendingPathComponent("bin/cswap-connector-wrapper.sh"), to: script)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        try write("plugin-\(version)/.claude-plugin/plugin.json", #"{ "version": "\#(version)" }"#)
        try write("release-\(version)/cswap-connector", "#!/bin/sh\necho \"\(version) ran $*\"\n")
        return script
    }

    func oldPlugin() throws -> URL {
        try otherPlugin("0.6.0", wrapper: Bundle.module.url(forResource: "Fixtures/wrapper-0.6.0", withExtension: "sh"))
    }

    func downloads(of version: String) -> Int {
        requests.filter { $0.hasSuffix("/v\(version)/cswap-connector") }.count
    }

    func run(_ script: URL, _ arguments: String...) throws -> String {
        try start(script.path, arguments).finish().out
    }

    @Test func `A session of 0_6_0 and one of this version do not replace each other's program`() throws {
        let old = try oldPlugin()
        for _ in 0..<3 {
            #expect(try run(old, "mcp") == "0.6.0 ran mcp\n")
            #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
            #expect(try run(old, "session-context") == "0.6.0 ran session-context\n")
            #expect(try wrapper("session-context").finish().out == "binary ran session-context\n")
        }
        #expect(downloads(of: "0.6.0") == 1)
        #expect(downloads(of: version) == 1)
        #expect(lines(data.appendingPathComponent("bin/version")) == ["0.6.0"])
    }

    @Test func `The shared folder of older versions is neither used nor created`() throws {
        #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: data.path) == ["versions"])
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)).subtracting(["last-used"]) == ["cswap-connector"])
    }

    @Test func `Two versions can be installed at the same time`() throws {
        let other = try otherPlugin("9.9.8")
        try write("delay", "2")
        let first = try start(other.path, ["mcp"]), second = try wrapper("mcp")
        let both = [folder, data.appendingPathComponent("versions/9.9.8")].map { $0.appendingPathComponent("install.lock").path }
        #expect(waitUntil { both.allSatisfy(FileManager.default.fileExists(atPath:)) }, "both installs run at once")
        #expect(first.finish().out == "9.9.8 ran mcp\n")
        #expect(second.finish().out == "binary ran mcp\n")
        #expect(downloads(of: "9.9.8") == 1)
        #expect(downloads(of: version) == 1)
        #expect(!both.contains(where: FileManager.default.fileExists(atPath:)))
    }

    @Test func `A failed download of one version does not hold up another`() throws {
        let other = try otherPlugin("9.9.8")
        try FileManager.default.removeItem(at: root.appendingPathComponent("release-9.9.8/cswap-connector"))
        #expect(try start(other.path, ["switch-at", "--status"]).finish().code == 7)
        #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
    }

    /// `path` is where the version that registered it has its program.
    @Test(arguments: ["0.6.0", "9.9.8"])
    func `A registration goes on with its own version after an update`(registered: String) throws {
        let old = registered == "0.6.0"
        _ = try run(old ? oldPlugin() : otherPlugin(registered), "mcp")
        let program = data.appendingPathComponent(old ? "bin/cswap-connector" : "versions/\(registered)/cswap-connector")
        let launchctl = FakeLaunchctl()
        let agent = SwitchAgent(label: "com.example.update", launchAgents: root.appendingPathComponent("LaunchAgents"), dataRoot: data,
                                runner: launchctl, uid: 501, sleep: { _ in })
        let options = SwitchAtOptions(from: from, to: to, at: 99, until: Date() + 3600, interval: 60, dryRun: false)
        _ = try agent.register(options, binary: program.path, cswap: "/opt/tools/cswap", environment: [:]).get()

        // The update: this version is installed and used.
        #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
        #expect(try wrapper("session-context").finish().out == "binary ran session-context\n")

        // What launchd does at the next login, or after a crash.
        let file = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: agent.plistURL), format: nil) as? [String: Any])
        let arguments = try #require(file["ProgramArguments"] as? [String])
        #expect(try start(arguments[0], Array(arguments.dropFirst())).finish().out.hasPrefix("\(registered) ran switch-at --from "))
    }

    @Test func `Every run of the program notes that its version is used`() throws {
        _ = try wrapper("mcp").finish()
        let note = folder.appendingPathComponent("last-used").path
        for command in ["mcp", "session-context", "stop-failure", "pending-hint", "switch-at"] {
            FileManager.default.createFile(atPath: note, contents: nil)
            try FileManager.default.setAttributes([.modificationDate: Date() - 86400], ofItemAtPath: note)
            _ = try wrapper(command).finish()
            let used = try #require(try FileManager.default.attributesOfItem(atPath: note)[.modificationDate] as? Date)
            #expect(Date().timeIntervalSince(used) < 60, "\(command)")
        }
    }

    @Test func `A folder that cannot be written to does not stop the program`() throws {
        _ = try wrapper("mcp").finish()
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("last-used"))
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        let result = try wrapper("session-context").finish()
        #expect(result.out == "binary ran session-context\n")
        #expect(result.err == "")
    }

    /// As when the clean-up of another session removes the file at that moment: it is there, but does not start.
    @Test(arguments: [("session-context", Int32(0)), ("stop-failure", 0), ("pending-hint", 0), ("mcp", 0), ("switch-at", 7)])
    func `A program that is gone when it is started does not make a hook fail`(command: String, code: Int32) throws {
        _ = try wrapper("mcp").finish()
        try write("data/versions/9.9.9/cswap-connector", "#!/nonexistent\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appendingPathComponent("cswap-connector").path)
        let result = try wrapper(command).finish()
        #expect(result.code == code)
        #expect(result.out == (command == "session-context" ? "cswap-connector: the v9.9.9 binary could not be started\n" : ""))
    }

    @Test func `An installer that comes second does not download again`() throws {
        _ = try wrapper("__install").finish()
        _ = try wrapper("__install").finish()
        #expect(downloads(of: version) == 1)
        #expect(!locked)
    }

    @Test func `Nobody waits when the folder cannot be created`() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: data.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: data.path) }
        let result = try wrapper("switch-at", "--status").finish()
        #expect(result.code == 7)
        #expect(result.err == "cswap-connector: cannot create the folder for the binary\n")
    }

    @Test func `A version that was removed is downloaded again`() throws {
        _ = try wrapper("mcp").finish()
        try FileManager.default.removeItem(at: folder)
        #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
        #expect(downloads(of: version) == 2)
    }
}
