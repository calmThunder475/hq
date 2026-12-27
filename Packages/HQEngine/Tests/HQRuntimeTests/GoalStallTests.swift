import Foundation
import HQModel
import Testing

@testable import HQRuntime

/// Trial-run finding 6: a goal that isn't moving says why, instead of "Working".
@Suite("Why a goal isn't moving")
struct GoalStallTests {
    /// The trial's shape: t1–t4 done, t5 paused, four tasks waiting behind it.
    static let trial: [TaskSummary] = {
        var tasks = (1...4).map { TaskSummary(id: "t\($0)", title: "T\($0)", role: "frontend-developer", state: .done) }
        tasks.append(
            TaskSummary(id: "t5", title: "README", role: "technical-writer", state: .paused, dependsOn: ["t4"]))
        tasks.append(TaskSummary(id: "t6", title: "Review", role: "tech-lead", state: .planned, dependsOn: ["t5"]))
        tasks.append(TaskSummary(id: "t7", title: "QA", role: "qa-engineer", state: .planned, dependsOn: ["t6"]))
        tasks.append(TaskSummary(id: "t8", title: "Ship", role: "ceo", state: .planned, dependsOn: ["t7"]))
        tasks.append(TaskSummary(id: "t9", title: "Retro", role: "ceo", state: .planned, dependsOn: ["t8"]))
        return tasks
    }()

    @Test func aPausedTaskWithDependentsIsTheReason() {
        #expect(GoalStall.reason(Self.trial) == "Waiting: t5 paused, 4 tasks depend on it")
        #expect(Self.trial[5].line(among: Self.trial) == "Waiting for t5")
        #expect(Self.trial[4].line(among: Self.trial) == "Paused by you")
    }

    @Test func aGoalWithWorkUnderWayIsMoving() {
        var tasks = Self.trial
        tasks[5].state = .working
        #expect(GoalStall.reason(tasks) == nil)
    }

    @Test func severalStuckTasksAreAllNamed() {
        let tasks = [
            TaskSummary(id: "a", title: "A", role: "r", state: .blocked(.question)),
            TaskSummary(id: "b", title: "B", role: "r", state: .blocked(.git)),
            TaskSummary(id: "c", title: "C", role: "r", state: .planned, dependsOn: ["a", "b"]),
        ]
        let expected =
            "Waiting: a waits for your answer, 1 task depends on it; "
            + "b has a merge conflict, 1 task depends on it"
        #expect(GoalStall.reason(tasks) == expected)
    }

    @Test func theSummaryNamesTheStallAndSaysNotMoving() {
        var summary = GoalSummary(
            id: "g", title: "G", state: .running, report: nil, done: 4, planned: 9, problem: nil)
        summary.stalled = true
        #expect(summary.stateLine == "Not moving · 4 of 9 tasks done")
    }
}
