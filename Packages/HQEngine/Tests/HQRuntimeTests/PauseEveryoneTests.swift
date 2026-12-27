import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// The menu bar's Pause everyone, Emergency stop and Let everyone carry on.
@Suite("Pausing the whole office")
struct PauseEveryoneTests {
    private func rig(_ states: [(String, TaskState)]) throws -> OfficeRig {
        let rig = try OfficeRig(), now = rig.office.store.now()
        try rig.office.store.write { db in
            try GoalRecord(
                id: "g1", title: "Shop", prompt: "x", workspaceKind: .none, state: .running, createdAt: now,
                updatedAt: now
            ).insert(db)
            for (id, state) in states {
                var task = TaskRecord(
                    goalId: "g1",
                    task: PlanTask(
                        id: id, role: "tech-lead", title: id, instructions: "x", doneWhen: [.review("ok")],
                        phase: .build), at: now)
                task.sessionId = "s-\(id)"
                task.set(state, at: now)
                try task.insert(db)
            }
            try QuestionRecord(
                id: "q1", sessionId: "s-asks", goalId: "g1", taskId: "asks", question: "Which colour?",
                optionsJson: "[]", recommended: nil, kind: nil, createdAt: now
            ).insert(db)
        }
        return rig
    }

    private func states(_ rig: OfficeRig) throws -> [String: TaskState] {
        try rig.office.store.tasks(goal: "g1").reduce(into: [:]) { $0[$1.id] = $1.taskState }
    }

    @Test(arguments: [false, true]) func everyoneCarriesOnButNotWhoWasPausedBefore(emergency: Bool) async throws {
        let rig = try rig([
            ("busy", .working), ("asks", .blocked(.question)), ("alone", .paused), ("over", .done),
        ])
        let office = rig.office
        #expect(try await !office.snapshot().isPaused)
        // Twice in a row: the second one still knows who was stopped by the first.
        for _ in 0..<2 {
            if emergency { try await office.emergencyStop() } else { try await office.pauseEveryone() }
        }
        #expect(try states(rig) == ["busy": .paused, "asks": .paused, "alone": .paused, "over": .done])
        let paused = try await office.snapshot()
        #expect(paused.isPaused && paused.statusLine == "Everyone is paused · 1 waiting")

        try await office.letEveryoneCarryOn()
        #expect(
            try states(rig) == ["busy": .working, "asks": .blocked(.question), "alone": .paused, "over": .done],
            "a question that is still open is still waited for")
        #expect(try await !office.snapshot().isPaused)
        await rig.tearDown()
    }
}
