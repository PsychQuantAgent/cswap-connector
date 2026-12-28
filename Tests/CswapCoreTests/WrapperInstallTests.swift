import Foundation
import Testing

/// Runs a copy of the plugin's wrapper with a stub `curl` that serves a fake
/// release from a local folder. No test reaches the network or the real binary.
final class WrapperInstallTests {
    let root = temporaryDirectory()
    var plugin: URL { root.appendingPathComponent("a plugin") }
    var data: URL { root.appendingPathComponent("data") }
    /// Where this version is installed.
    var folder: URL { data.appendingPathComponent("versions/\(version)") }
    var lock: URL { folder.appendingPathComponent("install.lock") }
    var requests: [String] { lines(root.appendingPathComponent("requests")) }
    let version = "9.9.9"

    init() throws {
        let files = FileManager.default
        for dir in ["stubs", "release", "a plugin/bin", "a plugin/.claude-plugin", "data"] {
            try files.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        try files.copyItem(at: WrapperTests.plugin.appendingPathComponent("bin/cswap-connector-wrapper.sh"),
                           to: plugin.appendingPathComponent("bin/cswap-connector-wrapper.sh"))
        try write("a plugin/.claude-plugin/plugin.json", #"{ "version": "\#(version)" }"#)
        try write("release/cswap-connector", "#!/bin/sh\necho \"binary ran $*\"\ncase \"$1\" in switch-at|plan-rules) exit 5 ;; esac\nexit 0\n")
        try stub("curl", """
        for last; do :; done
        for arg; do case "$arg" in https:*) url="$arg" ;; esac; done
        echo "$url" >> "\(root.path)/requests"
        version="${url%/*}"; release="\(root.path)/release-${version##*/v}"
        [ -d "$release" ] || release="\(root.path)/release"
        file="$release/${url##*/}"
        case "$url" in
          *.sha256) shasum -a 256 "$release/cswap-connector" ;;
          *) sleep "$(cat "\(root.path)/delay" 2>/dev/null || echo 0)"; [ -f "$file" ] || exit 22; cp "$file" "$last" ;;
        esac
        """)
        try stub("sw_vers", "echo 15.0")
    }

    func write(_ path: String, _ text: String) throws {
        try text.write(to: root.appendingPathComponent(path), atomically: true, encoding: .utf8)
    }

    func stub(_ name: String, _ body: String) throws {
        try write("stubs/\(name)", "#!/bin/sh\n\(body)\n")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.appendingPathComponent("stubs/\(name)").path)
    }

    func lines(_ url: URL) -> [String] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    final class Run {
        let process = Process()
        let out = Pipe(), err = Pipe()
        func finish() -> (code: Int32, out: String, err: String) {
            let output = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let errors = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, output, errors)
        }
    }

    func start(_ executable: String, _ arguments: [String]) throws -> Run {
        let run = Run()
        run.process.executableURL = URL(fileURLWithPath: executable)
        run.process.arguments = arguments
        run.process.environment = [
            "PATH": "\(root.path)/stubs:/usr/bin:/bin:/usr/sbin", "HOME": root.path,
            "CLAUDE_PLUGIN_DATA": data.path, "CLAUDE_PLUGIN_ROOT": plugin.path,
        ]
        run.process.standardInput = FileHandle.nullDevice
        run.process.standardOutput = run.out
        run.process.standardError = run.err
        try run.process.run()
        return run
    }

    func wrapper(_ arguments: String...) throws -> Run {
        try start(plugin.appendingPathComponent("bin/cswap-connector-wrapper.sh").path, arguments)
    }

    func waitUntil(_ condition: () -> Bool) -> Bool {
        for _ in 0..<100 where !condition() { Thread.sleep(forTimeInterval: 0.1) }
        return condition()
    }

    var installed: Bool { FileManager.default.isExecutableFile(atPath: folder.appendingPathComponent("cswap-connector").path) }
    var locked: Bool { FileManager.default.fileExists(atPath: lock.path) }
    var leftovers: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("download.") }
    }

    // MARK: - First session after an install (#6)

    @Test func `The MCP server connects while the hook's install is still running`() throws {
        try write("delay", "4")
        let started = Date()
        let hook = try wrapper("session-context").finish()
        #expect(Date().timeIntervalSince(started) < 3, "the hook waited for the download")
        #expect(hook.out == "cswap-connector: installing the v9.9.9 binary in the background; account usage appears from the next session\n")

        let mcp = try wrapper("mcp").finish()
        #expect(mcp.out == "binary ran mcp\n")
        #expect(mcp.err == "")
        #expect(requests.filter { !$0.hasSuffix(".sha256") }.count == 1, "one download for both")
        #expect(!locked)
    }

    @Test(arguments: [SIGTERM, SIGKILL])
    func `A session that ends during the download leaves no lock, and the download finishes`(signal: Int32) throws {
        try write("delay", "2")
        let mcp = try wrapper("mcp")
        #expect(waitUntil { locked })
        kill(mcp.process.processIdentifier, signal)
        _ = mcp.finish()
        #expect(waitUntil { installed && !locked })
        #expect(leftovers.isEmpty)
        #expect(try wrapper("session-context").finish().out == "binary ran session-context\n")
    }

    @Test func `A stopped installer removes its lock and its partial download`() throws {
        try write("delay", "1")
        let installer = try wrapper("__install")
        #expect(waitUntil { !leftovers.isEmpty })
        kill(installer.process.processIdentifier, SIGTERM)
        _ = installer.finish()
        #expect(!locked)
        #expect(leftovers.isEmpty)
    }

    @Test func `A lock left by a killed installer does not block the next hook`() throws {
        let gone = try start("/usr/bin/true", [])
        _ = gone.finish()
        try FileManager.default.createDirectory(at: lock, withIntermediateDirectories: true)
        try write("data/versions/9.9.9/install.lock/pid", "\(gone.process.processIdentifier)\n")

        _ = try wrapper("session-context").finish()
        #expect(waitUntil { installed && !locked })
    }

    @Test func `A lock from an older version, without a pid, expires`() throws {
        try FileManager.default.createDirectory(at: lock, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate: Date() - 150], ofItemAtPath: lock.path)
        #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
    }

    // MARK: - switch-at

    @Test(arguments: ["switch-at", "plan-rules"])
    func `A command waits for the install and passes its arguments and exit code on`(command: String) throws {
        try write("delay", "1")
        let result = try wrapper(command, "--status").finish()
        #expect(result.out == "binary ran \(command) --status\n")
        #expect(result.code == 5)
    }

    @Test(arguments: ["switch-at", "plan-rules"])
    func `A failed download is reported`(command: String) throws {
        try FileManager.default.removeItem(at: root.appendingPathComponent("release/cswap-connector"))
        let result = try wrapper(command, "--status").finish()
        #expect(result.code == 7)
        #expect(result.err == "cswap-connector: binary download failed recently; retry in under 15 min\n")
        #expect(!installed && !locked && leftovers.isEmpty)
    }

    @Test func `A wrong checksum is not installed`() throws {
        try stub("shasum", "echo \"$RANDOM$$  x\"")
        #expect(try wrapper("switch-at", "--status").finish().code == 7)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("cswap-connector").path))
    }

    // MARK: - Versions

    @Test func `macOS 14 gets 0.2.0, which has no switch-at`() throws {
        try stub("sw_vers", "echo 14.7")
        let refused = try wrapper("switch-at", "--status").finish()
        #expect(refused.code == 7)
        #expect(refused.err == "cswap-connector: switch-at needs macOS 15\n")
        #expect(try wrapper("mcp").finish().out == "binary ran mcp\n")
        #expect(requests.first?.hasSuffix("/releases/download/v0.2.0/cswap-connector") == true)
    }

    // MARK: - Hook and server declarations (#2)

    @Test func `Every hook command works when the plugin path has a space`() throws {
        _ = try wrapper("__install").finish()
        let hooks = try #require(try JSONSerialization.jsonObject(
            with: Data(contentsOf: WrapperTests.plugin.appendingPathComponent("hooks/hooks.json"))) as? [String: [String: [[String: Any]]]])
        let commands = hooks["hooks"]!.values.joined().flatMap { $0["hooks"] as! [[String: Any]] }.map { $0["command"] as! String }
        #expect(commands.count == 3)
        for command in commands {
            let result = try start("/bin/sh", ["-c", command]).finish()
            #expect(result.out.hasPrefix("binary ran "), "\(command): \(result.err)")
        }
    }

    @Test func `The MCP server is declared without a shell`() throws {
        let config = try #require(try JSONSerialization.jsonObject(
            with: Data(contentsOf: WrapperTests.plugin.appendingPathComponent(".mcp.json"))) as? [String: [String: [String: Any]]])
        let server = try #require(config["mcpServers"]?["cswap"])
        // `command` is one executable path, so a space in it needs no quotes.
        #expect(server["command"] as? String == "${CLAUDE_PLUGIN_ROOT}/bin/cswap-connector-wrapper.sh")
        #expect(server["args"] as? [String] == ["mcp"])
    }
}
