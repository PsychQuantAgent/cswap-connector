import Foundation
import Testing
@testable import CswapCore

/// The clean-up of old versions (#22). It must never remove a program that something still uses.
struct ProgramVersionsTests {
    let root = temporaryDirectory()
    var data: URL { root.appendingPathComponent("data") }
    var launchAgents: URL { root.appendingPathComponent("LaunchAgents") }
    let environment = [QueueAgent.labelVariable: "com.example.versions"]
    var agent: QueueAgent {
        QueueAgent(dataRoot: data, environment: environment, binary: nil, cswap: nil, launchAgents: launchAgents, runner: FakeLaunchctl(), uid: 501, sleep: { _ in })
    }
    var old: OldRegistration { OldRegistration(dataRoot: data, environment: environment, launchAgents: launchAgents, runner: FakeLaunchctl(), uid: 501) }
    let day: TimeInterval = 86400

    func path(_ version: String) -> URL { data.appendingPathComponent("versions/\(version)") }
    func program(_ version: String) -> URL { path(version).appendingPathComponent("cswap-connector") }
    func exists(_ version: String) -> Bool { FileManager.default.fileExists(atPath: program(version).path) }

    func date(_ url: URL, _ days: Double) throws {
        try FileManager.default.setAttributes([.modificationDate: Date() - days * day], ofItemAtPath: url.path)
    }

    /// Installed and last used so many days ago.
    func install(_ version: String, used days: Double, extra: String? = nil) throws {
        try FileManager.default.createDirectory(at: path(version), withIntermediateDirectories: true)
        for name in ["cswap-connector", "last-used"] + (extra.map { [$0] } ?? []) {
            try Data("x".utf8).write(to: path(version).appendingPathComponent(name))
        }
        try date(path(version).appendingPathComponent("last-used"), days)
        try date(path(version), days + 1)
    }

    func register(_ name: String, _ program: String, key: String? = nil) throws {
        try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: key.map { ["Label": name, $0: program, "ProgramArguments": ["cswap", "switch-at"]] }
            ?? ["Label": name, "ProgramArguments": [program, "switch-at"]], format: .xml, options: 0)
            .write(to: launchAgents.appendingPathComponent("\(name).plist"))
    }

    @discardableResult
    func cleanUp(running: Set<String>? = ["/bin/sh"]) -> [String] {
        ProgramVersions(agent: agent, old: old, running: { running }).removeUnused()
    }

    @Test func `A version is removed after 14 days without use`() throws {
        try install("0.7.0", used: 15)
        try install("0.8.0", used: 13)
        try install("0.10.0", used: 0)
        #expect(cleanUp() == ["0.7.0"])
        #expect(!FileManager.default.fileExists(atPath: path("0.7.0").path))
        #expect(exists("0.8.0") && exists("0.10.0"))
    }

    @Test func `A version that was just installed counts as used`() throws {
        try install("0.7.0", used: 15)
        try FileManager.default.removeItem(at: path("0.7.0").appendingPathComponent("last-used"))
        #expect(cleanUp().isEmpty)
        try date(path("0.7.0"), 15)
        #expect(cleanUp() == ["0.7.0"])
    }

    @Test func `A version that was installed again counts as used, whatever its old note says`() throws {
        try install("0.7.0", used: 100)
        try date(path("0.7.0"), 0)
        #expect(cleanUp().isEmpty)
    }

    @Test func `What a stopped download left goes too`() throws {
        try install("0.7.0", used: 15, extra: "download.a1B2c3")
        try Data().write(to: path("0.7.0").appendingPathComponent("last-download-failure"))
        try FileManager.default.createDirectory(at: path("0.7.0").appendingPathComponent("install.lock"), withIntermediateDirectories: true)
        try Data("1\n".utf8).write(to: path("0.7.0").appendingPathComponent("install.lock/pid"))
        try date(path("0.7.0"), 15)
        #expect(cleanUp() == ["0.7.0"])
        #expect(!FileManager.default.fileExists(atPath: path("0.7.0").path))
    }

    // MARK: - Used

    // spectra-scenario: program-install / A registration that runs longer than 14 days / Kept while it is registered
    @Test func `A registered version stays, under every label, until its registration is gone`() throws {
        for version in ["0.7.0", "0.8.0", "0.9.0"] { try install(version, used: 100) }
        try register("com.example.versions", program("0.7.0").path)
        try register("com.example.another", program("0.8.0").path)
        #expect(cleanUp() == ["0.9.0"])
        try FileManager.default.removeItem(at: old.plistURL)
        #expect(cleanUp() == ["0.7.0"])
        #expect(exists("0.8.0"))
    }

    @Test func `A program named by the key Program is registered`() throws {
        try install("0.7.0", used: 100)
        try register("com.example.another", program("0.7.0").path, key: "Program")
        #expect(cleanUp().isEmpty)
    }

    /// The wrapper sets the date before it starts the program.
    @Test func `A version that is started during the clean-up stays`() throws {
        try install("0.7.0", used: 100)
        let removed = ProgramVersions(agent: agent, old: old, running: {
            try? date(path("0.7.0").appendingPathComponent("last-used"), 0)
            return ["/bin/sh"]
        }).removeUnused()
        #expect(removed.isEmpty)
        #expect(exists("0.7.0"))
    }

    @Test func `A path through a symbolic link is the same path`() throws {
        try install("0.7.0", used: 100)
        try install("0.8.0", used: 100)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: data)
        try register("com.example.versions", link.appendingPathComponent("versions/0.7.0/cswap-connector").path)
        #expect(cleanUp(running: [link.appendingPathComponent("versions/0.8.0/cswap-connector").path]).isEmpty)
    }

    @Test func `A running version stays`() throws {
        try install("0.7.0", used: 100)
        #expect(cleanUp(running: [program("0.7.0").path]).isEmpty)
        #expect(exists("0.7.0"))
    }

    // MARK: - In doubt nothing is removed

    @Test func `Nothing goes when the running programs are not known`() throws {
        try install("0.7.0", used: 100)
        #expect(cleanUp(running: nil).isEmpty)
        #expect(cleanUp(running: []).isEmpty)
        #expect(exists("0.7.0"))
    }

    @Test(arguments: ["com.example.versions", "com.psychquantagent.cswap-connector.switch-at"])
    func `Nothing goes while a registration of ours cannot be read`(name: String) throws {
        try install("0.7.0", used: 100)
        try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)
        try Data("<plist".utf8).write(to: launchAgents.appendingPathComponent("\(name).plist"))
        #expect(cleanUp().isEmpty)
    }

    @Test func `A broken file of another program does not matter`() throws {
        try install("0.7.0", used: 100)
        try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)
        try Data("<plist".utf8).write(to: launchAgents.appendingPathComponent("com.example.other.plist"))
        #expect(cleanUp() == ["0.7.0"])
    }

    @Test func `Nothing goes when the folder of registrations cannot be read`() throws {
        try install("0.7.0", used: 100)
        try Data().write(to: launchAgents)
        #expect(cleanUp().isEmpty)
    }

    /// 0.7.0 holds this lock while it changes its registration.
    @Test(arguments: ["com.example.versions", "com.example.another"])
    func `Nothing goes while a registration is being changed`(label: String) throws {
        try install("0.7.0", used: 100)
        let file = open(data.appendingPathComponent("\(label).lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        try #require(flock(file, LOCK_EX) == 0)
        #expect(cleanUp().isEmpty)
        // Closing alone is not enough while another test starts a process, which has a copy of the file until its program runs.
        flock(file, LOCK_UN)
        close(file)
        #expect(cleanUp() == ["0.7.0"])
    }

    // MARK: - Only our version folders

    @Test func `Anything that is not one of our version folders stays as it is`() throws {
        for name in ["notes", "0.7", "0.7.0.1", "0.7.0-beta", "v0.7.0", "0.7.x", ".7.0", "０.7.0"] { try install(name, used: 100) }
        try install("0.7.0", used: 100, extra: "my file")
        try install("0.7.3", used: 100, extra: "download.notes.txt")
        try Data().write(to: path("0.7.1"))
        let elsewhere = root.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try Data().write(to: elsewhere.appendingPathComponent("cswap-connector"))
        try FileManager.default.createSymbolicLink(at: path("0.7.2"), withDestinationURL: elsewhere)
        try date(elsewhere, 100)
        // The program of 0.6.0 and older.
        let shared = data.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        try Data().write(to: shared.appendingPathComponent("cswap-connector"))
        try date(shared, 100)

        let before = try #require(FileManager.default.enumerator(atPath: data.path)?.allObjects as? [String])
        #expect(cleanUp().isEmpty)
        #expect(Set(try #require(FileManager.default.enumerator(atPath: data.path)?.allObjects as? [String])).subtracting(before) == ["com.example.versions.lock"])
        #expect(Set(before).isSubset(of: Set(FileManager.default.enumerator(atPath: data.path)?.allObjects as? [String] ?? [])))
        #expect(FileManager.default.fileExists(atPath: elsewhere.appendingPathComponent("cswap-connector").path))
    }

    @Test func `A folder in place of a program is not a program`() throws {
        try install("0.7.0", used: 100)
        try FileManager.default.removeItem(at: program("0.7.0"))
        try FileManager.default.createDirectory(at: program("0.7.0"), withIntermediateDirectories: true)
        try Data().write(to: program("0.7.0").appendingPathComponent("something"))
        try date(path("0.7.0"), 100)
        #expect(cleanUp().isEmpty)
        #expect(exists("0.7.0"))
    }

    // MARK: - With the built program

    /// The background read of the logs that session starts begin. HOME is a temporary folder.
    func usageUpdate() throws {
        let process = Process()
        process.executableURL = MCPTests.binary
        process.arguments = ["usage-update"]
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": root.path, "CLAUDE_PLUGIN_DATA": data.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    @Test func `The background update removes an old version, but not the one of an open session`() throws {
        try install("0.7.0", used: 100)
        try install("0.8.0", used: 100)
        try FileManager.default.removeItem(at: program("0.8.0"))
        try FileManager.default.copyItem(at: MCPTests.binary, to: program("0.8.0"))
        try date(path("0.8.0"), 100)
        let session = Process(), input = Pipe()
        session.executableURL = program("0.8.0")
        session.arguments = ["mcp"]
        session.environment = ["PATH": "/usr/bin:/bin", "HOME": root.path, "CLAUDE_PLUGIN_DATA": data.path]
        session.standardInput = input
        session.standardOutput = FileHandle.nullDevice
        try session.run()

        try usageUpdate()
        #expect(!exists("0.7.0") && exists("0.8.0"))

        try input.fileHandleForWriting.close()
        session.waitUntilExit()
        try usageUpdate()
        #expect(!exists("0.8.0"))
    }
}
