import Foundation
import Testing
@testable import CswapCore

/// A better order found while a plan runs is only asked about: once, and by a hook that starts nothing.
struct PlanQuestionTests {
    let question = PlanQuestion(root: temporaryDirectory(), label: "com.example.question-test")

    func hours(_ value: Double) -> Date { start + value * 3600 }

    func progress(_ afterReset: AfterReset? = nil) -> PlanProgress {
        let plan = SwitchPlan(steps: [.init(email: a, leave: .standard), .init(email: b, leave: .standard, afterReset: afterReset),
                                      .init(email: c, leave: .standard)], until: planEnd, interval: 60)
        return PlanProgress(plan: plan, startedAt: start).noting(read(b: hours(2)), now: start)
    }

    func read(b reset: Date?, used: Double? = 0) -> [Account] {
        accounts(planUsage(active: a, [50, used, 5], resets: [a: hours(20), b: reset, c: hours(30)]))
    }

    @Test func `One reset is asked about once`() {
        let new = read(b: hours(170))
        let (first, text) = PlanQuestion.consider(progress(), new, now: hours(2))
        #expect(text?.hasPrefix(PlanQuestion.heading) == true)
        #expect(PlanQuestion.consider(first, new, now: hours(3)).1 == nil)
    }

    @Test func `Nothing is asked before the new window is reported`() {
        let (same, text) = PlanQuestion.consider(progress(), read(b: nil), now: hours(2))
        #expect(text == nil)
        #expect(same == progress())
        #expect(PlanQuestion.consider(same, read(b: hours(170)), now: hours(3)).1 != nil)
    }

    @Test(arguments: AfterReset.allCases)
    func `A reset the plan has an answer for raises no question`(choice: AfterReset) {
        #expect(PlanQuestion.consider(progress(choice), read(b: hours(170)), now: hours(2)).1 == nil)
    }

    @Test func `An order that is as good raises no question`() {
        // c is the only other account, and it resets later than b does again.
        let far = accounts(planUsage(active: a, [50, 0, 5], resets: [a: hours(20), b: hours(170), c: hours(171)]))
        let (considered, text) = PlanQuestion.consider(progress(), far, now: hours(2))
        #expect(text == nil)
        #expect(considered.considered == [b: hours(2)])
    }

    // MARK: - Handing it over

    @Test func `A prompt hands it over once`() {
        question.write("\(PlanQuestion.heading) b has reset")
        let store = PendingStore(root: question.root)
        let shown = PendingHintHook.handle(sessionID: "s", store: store, question: question)
        #expect(shown == "\(PlanQuestion.heading) b has reset\n\n\(PlanQuestion.instruction)")
        #expect(PendingHintHook.handle(sessionID: "s", store: store, question: question).isEmpty)
        #expect(try! FileManager.default.contentsOfDirectory(atPath: question.root.path).isEmpty)
    }

    @Test func `A session start hands it over, after the accounts`() {
        question.write("the question")
        let (reader, _) = reader(list: .result(0, Fixture.text("list_ok.json")))
        #expect(SessionContext.output(reader: reader, question: question).contains("the question"))
        #expect(!SessionContext.output(reader: reader, question: question).contains("the question"))
    }

    @Test func `The instruction leaves the decision to the user`() {
        #expect(PlanQuestion.instruction.contains("Replace it only if the user agrees to a new plan in this conversation"))
    }
}
