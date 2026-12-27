import Foundation
import GRDB
import HQBuilding
import HQModel
import HQOrchestrator
import HQStore

/// What stands in the office (owner change 18): everything, except what the owner switches off. No run and no CEO
/// decision reaches this.
extension Office {
    /// A switch on the Office items page.
    public func setPerk(_ perk: Perk, _ isOn: Bool) throws {
        var building = try building()
        building.setPerks(isOn ? building.perks.union([perk]) : building.perks.subtracting([perk]))
        try store.setSetting(building, Self.buildingKey)
    }

    /// Everyone's last finished task and how long the work on it took: it decides their break.
    static func finishes(_ db: Database, since: Date) throws -> [OfficeScene.Finish] {
        var last: [String: OfficeScene.Finish] = [:]
        let done = try TaskRecord.filter(Column("state") == "done" && Column("finished_at") > since)
            .order(Column("finished_at")).fetchAll(db)
        for task in done {
            guard let date = task.finishedAt else { continue }
            let seconds = try SessionRecord.filter(
                Column("goal_id") == task.goalId && Column("task_id") == task.id && Column("purpose") == "work"
            ).fetchAll(db).reduce(0) { sum, run in
                sum + (run.endedAt?.timeIntervalSince(run.startedAt) ?? 0)
            }
            let worker = Roster.key(task.who)
            last[worker] = .init(worker: worker, date: date, seconds: seconds)
        }
        return last.values.sorted { $0.worker < $1.worker }
    }
}
