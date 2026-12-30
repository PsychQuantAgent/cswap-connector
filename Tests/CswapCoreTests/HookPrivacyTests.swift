import Foundation
import Testing
@testable import CswapCore

/// What a hook gets must not reach the arguments or the environment of a process that it starts:
/// every user of the Mac can read arguments, and what a program inherits it passes on.
struct HookPrivacyTests {
    let root = temporaryDirectory()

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
}
