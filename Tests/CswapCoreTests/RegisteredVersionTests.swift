import Foundation
import Testing
@testable import CswapCore

/// A newer version finds a plan that an older one registered (#22). Each has its program at its own path.
extension SwitchAgentTests {
    /// Where 0.6.0 and older have their program, and where the first version with its own folder has it.
    static let olderPrograms = ["/data/bin/cswap-connector", "/data/versions/0.7.0/cswap-connector"]
    static let newer = "/data/versions/0.8.0/cswap-connector"

    func registerPlan(with program: String, replace: Bool = false, _ steps: [String] = [a, b, c]) -> Result<String, SwitchAgentError> {
        let plan = SwitchPlan(steps: steps.map { .init(email: $0, leave: .standard) }, until: planEnd, interval: 60)
        return agent.register(plan, replace: replace, binary: program, cswap: "/opt/tools/cswap", environment: [:])
    }

    func registeredProgram() throws -> String? { (try plist()["ProgramArguments"] as? [String])?.first }

    @Test(arguments: olderPrograms)
    func `A newer version shows the plan of an older one and does not change its program`(older: String) throws {
        _ = try registerPlan(with: older).get()
        #expect(agent.status().hasPrefix("registered and running: a plan of 3 accounts"))
        #expect(message(registerPlan(with: Self.newer))?.hasPrefix("one is already registered: ") == true)
        #expect(try registeredProgram() == older)
    }

    @Test(arguments: olderPrograms)
    func `A newer version cancels the plan of an older one`(older: String) throws {
        _ = try registerPlan(with: older).get()
        #expect(try agent.cancel().get().hasPrefix("cancelled: a plan of 3 accounts"))
        #expect(!launchctl.loaded)
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
    }

    @Test(arguments: olderPrograms)
    func `A plan that replaces one of an older version runs with the newer version`(older: String) throws {
        _ = try registerPlan(with: older).get()
        _ = try registerPlan(with: Self.newer, replace: true, [a, c]).get()
        #expect(try registeredProgram() == Self.newer)
    }

    @Test(arguments: olderPrograms)
    func `If the newer version cannot replace a plan, it goes on with its own version`(older: String) throws {
        _ = try registerPlan(with: older).get()
        launchctl.bootstrapFailures = 1
        #expect(message(registerPlan(with: Self.newer, replace: true, [a, c]))?.hasSuffix("; the running plan goes on unchanged") == true)
        #expect(try registeredProgram() == older)
        #expect(launchctl.running)
    }
}
