import Foundation
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// Trial finding 27: what a goal's row on the Task board says.
@Suite("The Task board's rows")
struct TaskBoardTests {
    private func goal(_ state: GoalState, done: Int = 0, planned: Int = 0) -> GoalSummary {
        GoalSummary(id: "g", title: "G", state: state, report: nil, done: done, planned: planned, problem: nil)
    }

    @Test func everyGoalSaysWhereItStands() {
        #expect(goal(.planning).stateLine == "Planning…" && goal(.planning).isPlanning)
        #expect(goal(.running, done: 3, planned: 7).stateLine == "3 of 7 tasks done")
        #expect(goal(.merged).stateLine == "Merged into HQ's copy")
        var queued = goal(.planning)
        queued.queued = true
        #expect(queued.stateLine == "Queued" && !queued.isPlanning && queued.startedLine(now: .now).hasPrefix("Added"))
        let all: [GoalState] = GoalState.allCases
        #expect(all.filter { goal($0).isFinished } == [.merged])
        #expect(all.allSatisfy { goal($0).nextStep.hasPrefix("Next: ") })
    }

    @Test func theDayIsSaidOnlyWhenItWasNotToday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12)))
        var goal = goal(.running)
        goal.started = noon
        let today = goal.startedLine(now: noon.addingTimeInterval(3600), calendar: calendar)
        let later = goal.startedLine(now: noon.addingTimeInterval(86_400), calendar: calendar)
        let nextYear = goal.startedLine(now: noon.addingTimeInterval(30 * 86_400), calendar: calendar)
        #expect(today.hasPrefix("Started at ") && !later.hasPrefix("Started at "))
        #expect(!later.contains("2026") && nextYear.contains("2026"))
    }

    @Test func aTitleMakesASafeFolderName() {
        #expect(Office.folderName("Notes / budget: v2") == "Notes - budget- v2")
        #expect(Office.folderName("../..") == "-" || !Office.folderName("../..").hasPrefix("."))
        #expect(Office.folderName(" . ") == "HQ goal")
        #expect(Office.folderName(String(repeating: "a", count: 200)).count == 80)
    }

    @Test func onlyAMergedGoalsWorkCanBeTaken() async throws {
        let rig = try OfficeRig()
        await #expect(throws: OrchestratorError.unknownGoal("g")) { try await rig.office.work(of: "g") }
        await #expect(throws: OrchestratorError.unknownGoal("g")) {
            try await rig.office.bringWork(of: "g", into: rig.root)
        }
        await rig.tearDown()
    }

    /// Trial finding 28a: the board says what a goal waits for, and merging that one starts it.
    @Test func mergingAGoalStartsTheOneThatWaitsForIt() async throws {
        let bin = URL(filePath: "/private/tmp/hq-bin-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: bin) }
        let runs = try TwoTaskGoal.workScripts()
        let rig = try OfficeRig(claude: try OfficeRig.standIn(in: bin, version: "2.1.353"), staff: EvalTests.repo) {
            try TwoTaskGoal.scripted(runs, paths: $0)
        }
        let office = rig.office
        try await office.launch()
        try await TwoTaskGoal.create(in: office, budgetToolCalls: nil)
        let now = office.store.now(), plan = TwoTaskGoal.plan
        var next = GoalRecord(
            id: "next", title: "Check it", prompt: "Check it.", workspaceKind: .none, state: .running, size: .medium,
            planJson: String(bytes: try JSONEncoder().encode(plan), encoding: .utf8), createdAt: now, updatedAt: now)
        next.afterGoalId = TwoTaskGoal.id
        let goal = next
        try office.store.write { db in
            try goal.insert(db)
            for task in plan.tasks {
                try TaskRecord(goalId: "next", task: task, at: now).insert(db)
                for after in task.dependsOn {
                    try TaskEdgeRecord(goalId: "next", taskId: task.id, afterTaskId: after, kind: "depends").insert(db)
                }
            }
        }
        #expect(await office.kick("next") == .waitingForGoal(TwoTaskGoal.id))
        let waiting = try #require(try await office.goals().first { $0.id == "next" })
        #expect(waiting.stateLine == "Waiting for \u{201C}A code word and its sign\u{201D}" && !waiting.stalled)
        #expect(waiting.nextStep.contains("starts by itself"))
        _ = await office.kick(TwoTaskGoal.id)
        try await office.merge(TwoTaskGoal.id)
        for _ in 0..<1000 where try office.store.goal("next")?.repoJson == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let sign = rig.office.setup.paths.work.appending(path: "next/\(TwoTaskGoal.signFile)")
        #expect(FileManager.default.fileExists(atPath: sign.path), "from the merged files")
        #expect(try await office.goals().first { $0.id == "next" }?.waitsFor == nil)
        _ = await office.settle("next")
        await rig.tearDown()
    }
}
