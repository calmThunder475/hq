import Foundation
import HQAdapters
import HQModel
import Testing

@testable import HQOrchestrator

@Suite("Naming the work")
struct WorkClassifierTests {
    static func task(
        _ title: String, role: String = "backend-developer", phase: Phase = .build, size: GoalSize = .small,
        instructions: String = "Do it."
    ) -> PlanTask {
        PlanTask(
            id: "t", role: role, title: title, instructions: instructions, dependsOn: [], doneWhen: [], size: size,
            phase: phase, skill: nil, touches: [])
    }

    @Test func tasksAreNamedByPhaseRoleTitleAndRisk() {
        func kind(_ task: PlanTask, _ goal: GoalSize = .medium, real: Bool = false) -> WorkKind {
            WorkClassifier.work(
                task, purpose: TaskPipeline.firstPurpose(task), goalSize: goal, realProject: real, diff: nil
            ).kind
        }
        #expect(kind(Self.task("Rename the helpers")) == .chore)
        #expect(kind(Self.task("Rename the helpers", instructions: "Also the auth tokens.")) == .code, "risky")
        #expect(kind(Self.task("Add a parser")) == .code)
        #expect(kind(Self.task("Add tests for the parser")) == .tests)
        #expect(kind(Self.task("Compare tools", role: "market-researcher", phase: .think)) == .research)
        #expect(kind(Self.task("Plan the parts", role: "tech-lead", phase: .plan)) == .architecture)
        #expect(kind(Self.task("Plan the parts", role: "tech-lead", phase: .plan), .small) == .smallPlanning)
        #expect(kind(Self.task("Check the login", role: "security-engineer")) == .securityReview)
        #expect(kind(Self.task("Review", role: "tech-lead", phase: .review)) == .review)
        #expect(kind(Self.task("Review", role: "tech-lead", phase: .review), real: true) == .finalReview)
        #expect(kind(Self.task("Ship", role: "ceo", phase: .ship)) == .chore)
    }

    @Test func aLargeOrRiskyDiffGetsALargeReview() {
        func kind(_ files: Int, _ lines: Int, _ instructions: String = "Do it.") -> WorkKind {
            WorkClassifier.work(
                Self.task("Add a parser", instructions: instructions), purpose: .review, goalSize: .small,
                realProject: false, diff: (files, lines)
            ).kind
        }
        #expect(kind(2, 40) == .review)
        #expect(kind(2, 301) == .riskyReview)
        #expect(kind(11, 40) == .riskyReview)
        #expect(kind(1, 5, "Store the password.") == .riskyReview)
    }

    @Test func goalsArePlannedBySize() {
        #expect(WorkClassifier.planning(prompt: "Write a greeting file.", realProject: false).kind == .smallPlanning)
        #expect(WorkClassifier.planning(prompt: "Fix a typo.", realProject: true).kind == .largePlanning)
        #expect(WorkClassifier.planning(prompt: "Do:\n- a\n- b\n- c", realProject: false).kind == .largePlanning)
    }

    @Test func longNotesAreCondensed() {
        let log = "start " + String(repeating: "x", count: 20_000) + " the error"
        let short = Condense.log(log)
        #expect(short.count < Condense.noteLimit + 100)
        #expect(short.hasPrefix("start") && short.hasSuffix("the error"))
        #expect(Condense.log("short") == "short")
    }
}
