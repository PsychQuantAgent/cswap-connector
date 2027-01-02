import Foundation
import Testing
@testable import CswapCore

/// What a hook gets must not reach the arguments or the environment of a process that it starts:
/// every user of the Mac can read arguments, and what a program inherits it passes on.
struct HookPrivacyTests {
    let root = programFolder()

    private func executable(_ name: String, _ body: String) throws -> String {
        let file = root.appendingPathComponent(name)
        try "#!/bin/sh\n\(body)\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file.path
    }

    private func text(_ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }

    private func output(_ path: String, _ arguments: [String]) throws -> String {
        let process = Process(), out = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = out
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    @Test func `A detached process gets its input, and none without one`() throws {
        let program = try executable("program", #"cat > "$1.part"; mv "$1.part" "$1""#)
        for (name, input) in [("a", "secret"), ("b", nil)] as [(String, String?)] {
            let file = root.appendingPathComponent(name)
            DetachedProcess.start(program, [file.path], input: input)(20)
            #expect(FileManager.default.fileExists(atPath: file.path))
            #expect(text(name) == input ?? "")
        }
    }

    @Test func `Neither cswap nor the waiting process shows the token or the input of the hook`() throws {
        _ = try executable("cswap", #"echo "$*" >> "\#(root.path)/seen"; env >> "\#(root.path)/seen"; exit 1"#)
        // Claude Code, for the waiting process: it ends when this one does.
        let session = Process()
        session.executableURL = URL(fileURLWithPath: "/bin/sleep")
        session.arguments = ["60"]
        try session.run()
        defer { session.terminate() }

        let hook = Process(), input = Pipe()
        hook.executableURL = MCPTests.binary
        hook.arguments = ["stop-failure"]
        hook.environment = [
            "PATH": "\(root.path):/usr/bin:/bin", "HOME": root.path, "CLAUDE_PLUGIN_DATA": root.path, "CLAUDE_PID": "\(session.processIdentifier)",
            "CLAUDE_CODE_MESSAGING_SOCKET": root.appendingPathComponent("none.sock").path, "CLAUDE_CODE_MESSAGING_TOKEN": "secret-token",
        ]
        hook.standardInput = input
        hook.standardOutput = FileHandle.nullDevice
        try hook.run()
        let limit = FakeLogs.limitText(resets: Date() + 86400)
        input.fileHandleForWriting.write(Data(#"{"session_id":"s1","error":"rate_limit","error_details":"secret-input","last_assistant_message":"\#(limit)"}"#.utf8))
        try input.fileHandleForWriting.close()
        hook.waitUntilExit()

        #expect(text("seen").contains("PATH="))
        #expect(!text("seen").contains("secret"))
        let id = try #require(StoppedSession.Store(root: root, process: session.processIdentifier).load()?.id)
        // -E shows the environment too, of processes of this user.
        let waiting = try output("/bin/ps", ["-Axww", "-E", "-o", "pid=,command="]).split(separator: "\n").filter { $0.contains("wait-for-switch \(id)") }
        #expect(waiting.count == 1)
        let line = try #require(waiting.first)
        #expect(!line.contains("secret"))
        if let process = pid_t(line.split(separator: " ")[0]) { kill(process, SIGTERM) }
    }

    /// From the command to the reminder to the switch, with the built program and a script named `cswap`.
    @Test func `The line at a break shows neither the token nor the input to other programs or files`() throws {
        let list = { (active: String) in queueList(active: active, [a: 85, b: 40], resets: [a: Date() + 4 * 86400, b: Date() + 5 * 86400], missing: [c]) }
        try list(a).write(to: root.appendingPathComponent("list"), atomically: true, encoding: .utf8)
        try list(b).write(to: root.appendingPathComponent("after"), atomically: true, encoding: .utf8)
        let record = #"echo "$*" >> "\#(root.path)/seen"; env >> "\#(root.path)/seen""#
        _ = try executable("cswap", """
        \(record)
        cd "\(root.path)" || exit 9
        case "$1" in
          list) if [ -f switched ]; then cat after; else cat list; fi ;;
          switch) touch switched; echo '{"schemaVersion":1,"switched":true}' ;;
          *) exit 99 ;;
        esac
        """)
        // Never the real launchctl.
        _ = try executable("launchctl", "case \"$1\" in print) exit 113 ;; esac")

        func run(_ arguments: [String], input: String = "") throws -> String {
            let process = Process(), stdin = Pipe(), out = Pipe()
            process.executableURL = MCPTests.binary
            process.arguments = arguments
            process.environment = ["PATH": "\(root.path):/usr/bin:/bin", "HOME": root.path, "CLAUDE_PLUGIN_DATA": root.appendingPathComponent("data").path,
                                   "CSWAP_CONNECTOR_AGENT_LABEL": "com.example.unused", "CLAUDE_CODE_MESSAGING_TOKEN": "secret-token"]
            process.standardInput = stdin
            process.standardOutput = out
            try process.run()
            stdin.fileHandleForWriting.write(Data(input.utf8))
            try stdin.fileHandleForWriting.close()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0, "\(arguments)")
            return String(decoding: data, as: UTF8.self)
        }
        #expect(try run(["queue", "set", a, b]).contains("After:"))
        // It is set above what is used already, and then the account is used further.
        #expect(try run(["queue", "remind", a, "90"]).contains("After:"))
        try queueList(active: a, [a: 91, b: 40], resets: [a: Date() + 4 * 86400, b: Date() + 5 * 86400], missing: [c]).write(to: root.appendingPathComponent("list"), atomically: true, encoding: .utf8)
        #expect(try run(["queue", "resume"]).contains("After:"))
        let input = #"{"session_id":"s1","background_tasks":[],"session_crons":[],"last_assistant_message":"secret-answer","prompt":"secret-prompt"}"#
        let shown = try run(["queue-ask"], input: input)
        #expect(shown.contains("systemMessage") && shown.contains("has used 91% of its week"))
        #expect(try run(["queue-ask"], input: input).isEmpty)
        #expect(try run(["pending-hint"], input: input).isEmpty)
        #expect(try run(["queue", "switch", b]).hasPrefix("switched: \(b)"))
        #expect(try run(["queue", "show"]).contains("\(a) -> \(b)"))

        #expect(text("seen").components(separatedBy: "switch 2 --json").count == 2)
        let files = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL])
        #expect(files.contains { $0.lastPathComponent == "history.jsonl" })
        for file in files { #expect((try? String(contentsOf: file, encoding: .utf8))?.contains("secret") != true, "\(file.lastPathComponent)") }
    }
}
