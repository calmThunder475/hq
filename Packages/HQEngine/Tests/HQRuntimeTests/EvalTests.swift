import Foundation
import HQAdapters
import HQGit
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQRuntime

@Suite("The eval set")
struct EvalTests {
    static let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func twentyGoalsFiveInTheSmokeSetEveryKindCovered() throws {
        let goals = try EvalGoal.load(Self.repo.appending(path: "Evals/goals"))
        #expect(goals.count == 20)
        #expect(Set(goals.map(\.id)).count == 20)
        let smoke = goals.filter(\.smoke)
        #expect(smoke.count == 5)
        #expect(Set(smoke.map(\.kind)) == Set(EvalGoal.Kind.allCases))
        for kind in EvalGoal.Kind.allCases { #expect(goals.filter { $0.kind == kind }.count >= 4, "\(kind)") }
        for goal in goals {
            #expect(!goal.expect.isEmpty, "\(goal.id) checks nothing")
            let words = goal.prompt.lowercased()
            for leaving in ["push", "deploy", "publish it", "send", "email"] {
                #expect(!words.contains(leaving) || words.contains("don't publish"), "\(goal.id): \(leaving)")
            }
        }
        #expect(EvalScorer.quotaNote(smoke).contains("5 goals"))
    }

    @Test func theScorerPassesAGoalThatReachesAReportWithItsFiles() async throws {
        let base = FileManager.default.temporaryDirectory.appending(path: "hq-eval-\(UUID().uuidString)")
        let paths = HQPaths(dataRoot: base.appending(path: "data"), workRoot: base.appending(path: "HQ"))
        try paths.createFolders()
        let clock = ImmediateClock()
        let store = try HQStore.open(paths: paths, clock: clock)
        let git = HQGit(paths: paths, redactor: Redactor(), policy: WorkspacePolicy(evalMode: true))
        let adapter = FakeAdapter(
            scenario: try Scenario.bundled("happy"), clock: clock, redactor: Redactor(), git: git.git)
        let orchestrator = Orchestrator(store: store, git: git, adapter: adapter, clock: clock)
        let goal = EvalGoal(
            id: "greeting", kind: .code, size: .small, title: "Add a greeting", prompt: "Write a greeting file.",
            smoke: true, expect: ["work/t2.txt"])
        var missing = goal
        missing.id = "missing"
        missing.expect = ["work/t2.txt", "nowhere.txt"]
        let scores = try await EvalRunner(orchestrator: orchestrator, store: store).run([goal, missing], prefix: "e")
        #expect(scores[0].passed)
        #expect(scores[0].planValid && scores[0].sizeMatched && scores[0].reported)
        #expect(scores[0].tasksDone == scores[0].tasksPlanned)
        #expect(scores[0].tokens > 0)
        #expect(!scores[1].passed)
        #expect(scores[1].expectedFound == 1)
        let summary = EvalScorer.summary(scores, date: "2026-12-20")
        #expect(summary.contains("| greeting | yes |"))
        #expect(summary.contains("1 of 2 passed"))
    }

    // MARK: Router against all-Large (synthetic scores: the real comparison waits for the owner's yes)

    static func scores(_ passed: Int, of count: Int, units: Double) -> [EvalScore] {
        (0..<count).map { index in
            EvalScore(
                goal: "g\(index)", planValid: true, sizeMatched: true, reported: index < passed, tasksDone: 1,
                tasksPlanned: 1, unchecked: 0, reviewRounds: 0, expectedFound: 1, expectedTotal: 1, ownerStops: 0,
                toolCalls: 1, tokens: 100, units: units, outcome: "report")
        }
    }

    @Test func theComparisonNeedsBothThePassRateAndTheSaving() {
        func passes(_ router: Int, _ units: Double) -> Bool {
            EvalComparison(
                router: Self.scores(router, of: 20, units: units), allLarge: Self.scores(18, of: 20, units: 100)
            ).passed
        }
        #expect(passes(18, 60))
        #expect(passes(17, 60), "5 points behind is allowed")
        #expect(!passes(16, 60), "10 isn't")
        #expect(!passes(20, 61), "39% isn't enough")
        let partial = EvalComparison(
            router: Self.scores(5, of: 5, units: 1), allLarge: Self.scores(18, of: 20, units: 100))
        #expect(!partial.passed, "both halves run the same goals")
    }

    @Test func theComparisonSaysWhatItCostsBeforeAnything() throws {
        let goals = try EvalGoal.load(Self.repo.appending(path: "Evals/goals"))
        let note = EvalComparison.quotaNote(goals)
        #expect(note.contains("40 goal runs"))
        #expect(note.contains("million tokens"))
    }
}
