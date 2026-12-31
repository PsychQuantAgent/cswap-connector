import Foundation
import Testing
@testable import CswapCore

/// Random sequences of everything that can happen to a queue. After each step the rules that must always hold are
/// checked against what the fake cswap knows, and not against what the queue has stored.
struct QueueRandomTests {
    /// Each seed gives one sequence, and a failure prints both. More of them: `CSWAP_RANDOM_SEQUENCES=2000 swift test --filter QueueRandomTests`.
    static let seeds = 23_000..<23_000 + (ProcessInfo.processInfo.environment["CSWAP_RANDOM_SEQUENCES"].flatMap(UInt64.init) ?? 40)
    static let steps = 50

    // spectra-scenario: account-queue / Whatever happens / Random sequences
    @Test(arguments: seeds)
    func `No switch without agreement, whatever happens`(seed: UInt64) {
        let world = QueueWorld(seed: seed)
        for _ in 0..<Self.steps where world.broken == nil { world.step() }
        if let broken = world.broken {
            Issue.record("\(broken)\nseed \(seed), \(world.steps.count) steps:\n\(world.steps.joined(separator: "\n"))")
        }
    }
}
