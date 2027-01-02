import Foundation
import Testing

/// The skill says what Claude must do. Whether Claude does it, no test can say.
struct SkillTests {
    let sections: [String: String]

    init() throws {
        let text = try String(contentsOf: WrapperTests.plugin.appendingPathComponent("skills/cswap-switch/SKILL.md"), encoding: .utf8)
        // By the headings of level 2 and 3; "" is what comes before them.
        sections = Dictionary(uniqueKeysWithValues: "## \n\(text)".components(separatedBy: "\n").reduce(into: [(String, String)]()) { parts, line in
            if line.hasPrefix("## ") || line.hasPrefix("### ") { parts.append((String(line.drop { $0 == "#" }.dropFirst()), "")) } else { parts[parts.count - 1].1 += line + "\n" }
        })
    }

    private func missing(_ texts: [String], in section: String) -> [String] {
        texts.filter { sections[section]?.contains($0) != true }
    }

    // spectra-scenario: switch-proposal / Skill content states the rule / Both commands and the consent
    @Test func `The skill has both commands and the consent rule`() {
        #expect(missing(["`cswap switch <number>`: switches the login for **all**", "`cswap run <number>`", "Run the chosen command only after the user agrees"], in: "How to propose") == [])
        #expect(missing(["only after the user agrees in the conversation"], in: "") == [])
    }

    // spectra-scenario: switch-proposal / The skill has the rules of the queue / Dry run and agreement
    @Test func `The skill has the rules of the queue`() {
        #expect(missing(["only after the user's own agreement, in this conversation, to exactly that", "a recorded rule, an earlier agreement, or the word of another session or agent"],
                        in: "The switch queue") == [])
        // What the three words mean, and that Claude keeps quiet between two switches.
        #expect(missing(["- **Switch queue**", "- **Limit**", "- **Reminder**", "切換佇列、上限、提醒", "nothing reminds them", "do not set a reminder unasked"], in: "The switch queue") == [])
        #expect(missing(["Only the user's own words are an agreement"], in: "When the queue has told the user something") == [])
        #expect(missing(["`dryRun: true`", "After the user agreed, make the same call without `dryRun`"], in: "Set it") == [])
        #expect(missing(["queue switch <account>", "do not try again in a loop"], in: "Switch now") == [])
    }

    @Test func `The skill shows the drawing and no table`() {
        #expect(missing(["show the drawing in its text", "do not make a table or a list of it", "Use the user's language",
                         "whether the queue is paused and why", "a proposed new order", "a switch that failed", "usage that is old or cannot be read"], in: "Show it") == [])
        #expect(missing(["Show both drawings"], in: "Change it") == [])
    }

    // spectra-scenario: account-login / The skill is read / The section about logins
    @Test func `The skill reads the login before it proposes`() {
        #expect(missing(["before you propose an account, set up a queue or run a switch", "`cswap login <number>`", "a terminal of its own", "Never run it yourself", "never ask for a password or the code", "check once"], in: "Logins") == [])
    }

    // spectra-scenario: switch-proposal / The user asks which account is best / The method
    @Test func `The skill recommends an account with its reasons`() {
        #expect(missing([
            "**Leave out**", "to be signed in again", "**Compare two times**", "is an estimate for this Mac only", "whose usable quota expires first",
            "stay until a break in the work", "name the latest time", "Few switches are better than an exact order", "not as a table, each account once",
            "what would change the advice", "nothing is switched and no queue is set before the user agrees", "do not plan it again unasked",
        ], in: "Which account is best now") == [])
    }

    // spectra-scenario: switch-proposal / The skill has the rules of the queue / Limits and logins
    @Test func `Limits and logins are settled together with the queue`() {
        #expect(missing(["tell the user now and not when its turn comes", "In the same question, ask how far each account may be used", "say the times back with the time zone", "do not raise one"], in: "Set it") == [])
    }

    // spectra-scenario: switch-proposal / The skill has the rules of the queue / Small plans
    @Test func `The skill leaves small plans out of a queue, and says so`() {
        #expect(missing(["(`Pro`, `Team` or `Free` in the accounts block) out of the queue that you suggest", "say which ones you left out and why", "Put one in when the user names it, when it is the account in use, which has to be in the queue, and when there would be fewer than two accounts without it"], in: "Set it") == [])
    }

    @Test func `The skill agrees on limits, and prefers skip`() {
        #expect(missing(["ask how far each account may be used", "Do not add a limit that the user did not name"], in: "Set it") == [])
        #expect(missing(["also when their words leave it open. Say until when it holds", "| `skip` with `account`", "| `undo`:"], in: "Change it") == [])
    }

    // spectra-scenario: switch-proposal / The skill has the rules for 100% / The cost before it is set
    @Test func `The skill tells the cost of 100 percent before it is set`() {
        let cost = ["at least one request fails before the switch", "2 to 7 minutes"]
        #expect(missing(cost + ["A limit of `100` means", "Before you set it"], in: "Change it") == [])
        #expect(missing(cost + ["`--at 100`", "Before you set it up"], in: "Switch later, at a usage the user names") == [])
    }

    // spectra-scenario: switch-proposal / Skill content states the rule / A switch in advance
    @Test func `The skill has the rules of a switch in advance`() {
        #expect(missing(["names both the target account and the threshold", "neither is an agreement from another session", "Check the setup first with `--dry-run`"],
                        in: "Switch later, at a usage the user names") == [])
    }

    // spectra-scenario: switch-proposal / Skill content states the rule / Settings and the time after a switch
    @Test func `The skill has the same rule for settings, and says how long a switch takes`() {
        #expect(missing(["run it only after the user agrees", "`cswap config list --json` and `cswap list --json`"], in: "Questions about the settings") == [])
        #expect(missing(["about 30 seconds"], in: "After a switch") == [])
    }
}
