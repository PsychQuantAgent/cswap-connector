import Foundation
@testable import CswapCore

/// A CommandRunner that returns canned output and records every invocation.
final class StubRunner: CommandRunner, @unchecked Sendable {
    enum Response {
        case result(Int32, String)
        case failure(CommandFailure)
    }

    private let lock = NSLock()
    private var responses: [String: Response]
    private(set) var calls: [[String]] = []
    private var effects: [String: (inout [String: Response]) -> Void] = [:]

    init(_ responses: [String: Response]) {
        self.responses = responses
    }

    /// What a call changes, such as the answers to later ones.
    func answers(_ first: String, then effect: @escaping (inout [String: Response]) -> Void) { effects[first] = effect }

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        lock.lock(); calls.append(arguments); let response = responses[arguments.first ?? ""]; effects[arguments.first ?? ""]?(&responses); lock.unlock()
        switch response {
        case .result(let code, let out): return CommandResult(exitCode: code, stdout: Data(out.utf8))
        case .failure(let failure): throw failure
        case nil: throw CommandFailure.notFound
        }
    }
}

enum Fixture {
    static func text(_ name: String) -> String {
        let url = Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)!
        return try! String(contentsOf: url, encoding: .utf8)
    }
}

let taipei = TimeZone(identifier: "Asia/Taipei")!

func reader(list: StubRunner.Response? = nil, auto: StubRunner.Response? = nil) -> (Reader, StubRunner) {
    var responses: [String: StubRunner.Response] = [:]
    if let list { responses["list"] = list }
    if let auto { responses["auto"] = auto }
    let stub = StubRunner(responses)
    return (Reader(runner: stub, platformSupported: true), stub)
}

/// A folder that is first on `PATH` for the built program. Its `launchctl` knows no job, so that no test reaches the real one.
func programFolder() -> URL {
    let folder = temporaryDirectory(), fake = folder.appendingPathComponent("launchctl")
    try! "#!/bin/sh\nexit 113\n".write(to: fake, atomically: true, encoding: .utf8)
    try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    return folder
}

func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("cswap-connector-tests-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
