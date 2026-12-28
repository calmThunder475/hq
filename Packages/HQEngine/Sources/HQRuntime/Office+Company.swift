import Foundation
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// The staff and the projects, for the app.
extension Office {
    /// Starts the 3-minute look at the board. It sleeps in between and does nothing while nobody waits.
    func watchWorkload() {
        guard workload == nil else { return }
        let (clock, tick) = (setup.clock, setup.config.timeouts.hiringTick)
        workload = Task { [weak self] in
            while !Task.isCancelled {
                guard (try? await clock.sleep(for: tick)) != nil else { return }
                _ = try? await self?.checkWorkload()
                try? await self?.openTrainingReport()
                await self?.trainIfNight()
                try? await self?.checkGstack()
                await self?.checkProjects()
            }
        }
    }

    @discardableResult
    func checkWorkload() async throws -> [Hiring.Decision] {
        let orchestrator = orchestrator
        return try await WorkloadCheck(
            company: company, slots: orchestrator.slots, opened: opened,
            farewell: { try await orchestrator.sayFarewell($0.id, role: $0.role) }
        ).run()
    }

    /// The owner hires a copy by hand, within the same limits.
    @discardableResult
    public func hire(_ role: String) async throws -> EmployeeRecord {
        let new = try company.hire(role, why: "you hired them")
        await orchestrator.slots.setStaff(try company.byRole())
        return new
    }

    /// The task a copy is on, if it has one: the Staff window asks before pausing it.
    public func currentTask(of employee: String) throws -> TaskRecord? {
        try store.read { db in
            try TaskRecord.fetchAll(db).first {
                $0.employeeId == employee && !($0.taskState?.isFinished ?? true) && $0.taskState != .planned
            }
        }
    }

    /// The owner lets a copy go. One on a task has it paused first, and the task goes on with someone else once the owner
    /// resumes it.
    public func release(_ employee: String) async throws {
        if let task = try currentTask(of: employee), task.taskState != .paused {
            try await owner(of: task.goalId).pause(goal: task.goalId, task: task.id)
        }
        try company.release(employee, why: "you let them go")
        await orchestrator.slots.setStaff(try company.byRole())
    }

    @discardableResult
    public func setProject(_ name: String, priority: ProjectPriority) async throws -> Project {
        let project = try projects.set(name, priority: priority)
        await orchestrator.slots.setPriorities(try projects.priorities())
        return project
    }

    public func rename(_ employee: String, to name: String) throws { try company.rename(employee, to: name) }

    /// Everyone's name by employee id.
    public func names() throws -> [String: String] {
        Dictionary(try company.staff().map { ($0.id, $0.name) }) { first, _ in first }
    }

    /// Takes back an "Always for this employee"; the next such call asks the owner again.
    public func revoke(grant id: Int64) throws {
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: "UPDATE grants SET revoked_at = ? WHERE id = ? AND kind = 'persistent' AND revoked_at IS NULL",
                arguments: [now, id])
        }
    }
}
