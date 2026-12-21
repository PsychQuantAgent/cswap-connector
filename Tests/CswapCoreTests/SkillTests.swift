import Foundation
import Testing

/// What the shipped `cswap-switch` skill has to say. Whether Claude follows it is not tested here.
struct SkillTests {
    // spec-example: switch-proposal / the shipped skill file
    @Test func `The skill states the propose-only rule for switches and settings`() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("plugins/cswap-connector/skills/cswap-switch/SKILL.md")
        let text = try String(contentsOf: url, encoding: .utf8)

        let propose = try section("How to propose", of: text)
        #expect(propose.contains("`cswap switch <email>`"))
        #expect(propose.contains("`cswap run <email>`"))
        #expect(propose.contains("only after the user agrees"))
        let settings = try section("Questions about the settings", of: text)
        #expect(settings.contains("only after the user agrees"))
        #expect(settings.contains("`cswap config list --json` and `cswap list --json`"))
        #expect(try section("After a switch", of: text).contains("about 30 seconds"))
    }

    private func section(_ title: String, of text: String) throws -> String {
        let parts = text.components(separatedBy: "\n## ")
        return try #require(parts.first { $0.hasPrefix(title + "\n") }, "no section \(title)")
    }
}
