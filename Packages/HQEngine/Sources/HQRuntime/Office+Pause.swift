import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// The controls that stop the whole office, and the one that lets it go on.
extension Office {
    static let pausedKey = "office.paused"

    /// Emergency stop: every task paused, every grant revoked, every run ended, demo included.
    @discardableResult
    public func emergencyStop() async throws -> Int {
        holdTraining()
        // Remembering who worked is for later; it never keeps the stop from happening.
        try? rememberWorkers()
        let ended = try await orchestrator.emergencyStop()
        return ended + (try await demo.emergencyStop())
    }

    /// Pause everyone: pauses every unfinished task and keeps every grant.
    public func pauseEveryone() async throws {
        holdTraining()
        orchestrator.stopTraining()
        try rememberWorkers()
        for goal in try store.read({ db in try GoalRecord.fetchAll(db) }) {
            let owner = owner(of: goal.id)
            for task in try store.tasks(goal: goal.id) where !(task.taskState?.isFinished ?? true) {
                try await owner.pause(goal: goal.id, task: task.id)
            }
        }
    }

    /// Everyone who was stopped together goes on. Someone the owner had paused before that stays paused, and what
    /// Emergency stop revoked stays revoked.
    public func letEveryoneCarryOn() async throws {
        let together = try store.read { db in try Self.pausedTogether(db) }
        for task in together { try await owner(of: task.goalId).unpause(goal: task.goalId, task: task.id) }
        try store.setSetting([String](), Self.pausedKey)
        for goal in Set(together.map(\.goalId)) { Task { await self.kick(goal) } }
    }

    private func rememberWorkers() throws {
        let tasks = try store.read { db in
            let before = Set(try Self.pausedTogether(db).map(Self.place))
            return try TaskRecord.fetchAll(db).filter { task in
                guard let state = task.taskState, !state.isFinished else { return false }
                return state != .paused || before.contains(Self.place(task))
            }
        }
        try store.setSetting(tasks.map(Self.place), Self.pausedKey)
    }

    /// The tasks that were stopped together and still are.
    static func pausedTogether(_ db: Database) throws -> [TaskRecord] {
        guard
            let json = try String.fetchOne(
                db, sql: "SELECT value FROM settings WHERE key = ?", arguments: [pausedKey]),
            let places = try? JSONDecoder().decode(Set<String>.self, from: Data(json.utf8)), !places.isEmpty
        else { return [] }
        return try TaskRecord.filter(Column("state") == TaskState.paused.storage.state).fetchAll(db)
            .filter { places.contains(place($0)) }
    }

    private static func place(_ task: TaskRecord) -> String { "\(task.goalId)/\(task.id)" }
}
