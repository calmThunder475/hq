import Foundation
import GRDB
import HQAdapters
import HQBuilding
import HQModel
import HQOrchestrator
import HQStore

/// What the 3D office shows, read from the records and the live runs. Nothing here is made up: an empty store is a quiet
/// office.
extension Office {
    public func scene() throws -> OfficeScene {
        let pulses = orchestrator.pulses + demo.pulses
        let paused = pauseReason != nil, recently = store.now().addingTimeInterval(-3600)
        let staff = Set(try company.staff().map(\.id))
        return try store.read { db in
            var scene = OfficeScene()
            scene.paused = paused
            scene.training = Set(pulses.filter { $0.purpose == .training }.map { Roster.key($0.employee) })
            scene.runs = pulses.filter { $0.purpose != .training }.map(Self.run)
            let underWay = try GoalRecord.fetchAll(db).filter {
                [.planning, .awaitingApproval, .running, .budgetPaused].contains($0.state)
            }
            // Someone who has left hands their place back to the role's permanent employee.
            let all = try TaskRecord.fetchAll(db).map { task in
                var task = task
                if !staff.contains(task.employeeId ?? "") { task.employeeId = task.role }
                return task
            }
            let tasks = Dictionary(grouping: all, by: \.goalId)
            for goal in underWay {
                scene.jobs += Self.jobs(goal, tasks[goal.id] ?? [])
                scene.handovers += try Self.handovers(goal.id, tasks[goal.id] ?? [], db)
                let meetings = try Self.meetings(goal, tasks[goal.id] ?? [], pulses, db)
                scene.meetings += meetings
                scene.asking.formUnion(Self.asking(goal.id, tasks[goal.id] ?? [], pulses, meetings))
            }
            scene.parcels = try OwnerItem.all(db).map(Self.parcel)
            scene.decision = try QuestionRecord.filter(Column("state") == "pending" && Column("kind") == "decision")
                .order(Column("created_at")).fetchOne(db)?.question
            scene.shipped = try Self.shipped(tasks, db)
            scene.mishaps = try Self.mishaps(db)
            scene.finishes = try Self.finishes(db, since: recently)
            return scene
        }
    }

    static func run(_ pulse: RunPulse) -> OfficeScene.Run {
        let activity: OfficeScene.Activity =
            switch pulse.doing {
            case .reading: .reading
            case .writing: .typing
            case .thinking: .thinking
            }
        return OfficeScene.Run(
            id: pulse.session, goal: pulse.goal, task: pulse.task, worker: Roster.key(pulse.employee),
            activity: activity,
            heard: pulse.heard, toolRunning: !pulse.openTools.isEmpty,
            status: pulse.hasFailed ? .failed : pulse.isHeld ? .waiting : .running,
            recorded: pulse.goal == DemoGoal.id)
    }

    static func parcel(_ item: OwnerItem) -> OfficeScene.Parcel {
        let kind: OfficeScene.Parcel.Kind =
            switch item.kind {
            case .heldCall: .heldCall
            case .question: .question
            case .plan, .budget: .plan
            case .report, .training: .report
            }
        return OfficeScene.Parcel(
            id: item.id, kind: kind, goal: item.goal, task: item.task, worker: Roster.key(item.role), title: item.title)
    }

    /// The goal's unfinished tasks; while it is being planned, the CEO's planning.
    static func jobs(_ goal: GoalRecord, _ tasks: [TaskRecord]) -> [OfficeScene.Job] {
        if goal.state == .planning {
            return [
                OfficeScene.Job(
                    goal: goal.id, task: "plan", title: goal.title, worker: "ceo", state: .working,
                    since: goal.updatedAt)
            ]
        }
        return tasks.compactMap { task in
            guard let state = state(task.taskState) else { return nil }
            return OfficeScene.Job(
                goal: goal.id, task: task.id, title: task.title, worker: Roster.key(task.who), state: state,
                since: task.updatedAt)
        }.sorted { $0.task < $1.task }
    }

    /// Nil for finished work. A state HQ doesn't know shows as "?", never as work.
    static func state(_ state: TaskState?) -> OfficeScene.Job.State? {
        switch state {
        case .planned: .planned
        case .working, .inReview: .working
        case .done: nil
        case .blocked(.approval), .blocked(.question), .blocked(.decision), .blocked(.plan): .waiting
        case .blocked(.hooks), .blocked(.git), .failed: .stuck
        case .blocked(.budget), .paused: .paused
        case .asleep: .asleep
        case nil: .unknown
        }
    }

    /// One for each finished task that another one, already begun, builds on.
    static func handovers(_ goal: String, _ tasks: [TaskRecord], _ db: Database) throws -> [OfficeScene.Handover] {
        let begun = Set(
            try String.fetchAll(
                db, sql: "SELECT DISTINCT task_id FROM sessions WHERE goal_id = ?", arguments: [goal]))
        let roles = Dictionary(tasks.map { ($0.id, Roster.key($0.who)) }) { first, _ in first }
        return try TaskEdgeRecord.filter(Column("goal_id") == goal && Column("kind") == "depends")
            .order(Column("task_id"), Column("after_task_id")).fetchAll(db)
            .compactMap { edge in
                guard begun.contains(edge.taskId), let from = roles[edge.afterTaskId], let next = roles[edge.taskId]
                else { return nil }
                return OfficeScene.Handover(id: "\(goal)/\(edge.afterTaskId)>\(edge.taskId)", from: from, next: next)
            }
    }

    /// A meeting that has started and not been held yet, while its task works and does nothing else.
    static func meetings(
        _ goal: GoalRecord, _ tasks: [TaskRecord], _ pulses: [RunPulse], _ db: Database
    ) throws -> [OfficeScene.Meeting] {
        try tasks.filter { $0.taskState == .working }.compactMap { task in
            let mine = pulses.filter { $0.goal == goal.id && $0.task == task.id }
            guard mine.allSatisfy({ $0.purpose == .meeting }),
                let last = try EventRecord.filter(
                    Column("goal_id") == goal.id && Column("task_id") == task.id
                        && ["meeting.started", "meeting.held"].contains(Column("kind"))
                ).order(Column("seq").desc).fetchOne(db), last.kind == "meeting.started"
            else { return nil }
            let names = Self.payload(last)["attendees"]?.stringValue ?? ""
            let workers = names.components(separatedBy: ", ").filter { !$0.isEmpty }.map(Roster.key)
            // The CEO called it and writes the card, so the CEO sits in.
            return OfficeScene.Meeting(id: "\(goal.id)/\(task.id)", workers: ["ceo"] + workers.filter { $0 != "ceo" })
        }
    }

    /// Whoever's question the CEO is thinking about now, outside a meeting (owner change 13).
    static func asking(
        _ goal: String, _ tasks: [TaskRecord], _ pulses: [RunPulse], _ meetings: [OfficeScene.Meeting]
    ) -> Set<String> {
        let asked = pulses.filter { $0.goal == goal && $0.purpose == .meeting && $0.role == "ceo" }.map(\.task)
        return Set(
            tasks.filter { task in
                asked.contains(task.id) && !meetings.contains { $0.id == "\(goal)/\(task.id)" }
            }.map { Roster.key($0.who) }
        ).subtracting(["ceo"])
    }

    static func shipped(_ tasks: [String: [TaskRecord]], _ db: Database) throws -> [OfficeScene.Shipped] {
        let dates = Dictionary(
            try EventRecord.filter(Column("kind") == "goal.merged").order(Column("seq")).fetchAll(db)
                .compactMap { event in event.goalId.map { ($0, event.timestamp) } }
        ) { first, _ in first }
        return try GoalRecord.filter(
            Column("state") == GoalState.merged.rawValue && Column("id") != DemoGoal.id
        ).fetchAll(db).map { goal in
            let done = (tasks[goal.id] ?? []).filter { $0.taskState == .done }
                .sorted { ($0.phase, $0.id) < ($1.phase, $1.id) }
            var workers: [String] = []
            for role in done.map({ Roster.key($0.who) }) where !workers.contains(role) { workers.append(role) }
            return OfficeScene.Shipped(
                id: goal.id, title: goal.title, date: dates[goal.id] ?? goal.updatedAt, workers: workers)
        }
    }

    /// The last runs that went wrong, oldest first.
    static func mishaps(_ db: Database) throws -> [OfficeScene.Mishap] {
        try EventRecord.filter(Column("kind") == "run.ended").order(Column("seq").desc).limit(50).fetchAll(db)
            .compactMap { event in
                let payload = payload(event)
                guard payload["mishap"] == .bool(true), let role = payload["role"]?.stringValue,
                    let session = event.sessionId
                else { return nil }
                return OfficeScene.Mishap(id: session, worker: Roster.key(role), date: event.timestamp)
            }.reversed()
    }

    static func payload(_ event: EventRecord) -> [String: JSONValue] {
        (try? JSONDecoder().decode([String: JSONValue].self, from: Data(event.payload.utf8))) ?? [:]
    }

    // MARK: The building

    static let buildingKey = "office.building"

    /// The building as it was saved, with a desk for everyone on the staff now. A first launch gets the approved hall.
    public func building() throws -> Building {
        let saved = try store.setting(Building.self, Self.buildingKey)
        var building = saved.map { $0.version == Building.version ? $0 : $0.movedIn() } ?? Building()
        let staff = try company.staff().filter { orchestrator.hiredRoles.contains($0.role) }
        let ids = Set(staff.map { Roster.key($0.id) })
        for gone in building.workers.keys.sorted() where !ids.contains(gone) {
            building.release(gone, now: store.now())
        }
        for new in staff where building.workers[Roster.key(new.id)] == nil {
            building.hire(Worker(role: new.role, id: Roster.key(new.id), temporary: !new.permanent))
        }
        building.tidy(now: store.now())
        if building != saved { try store.setSetting(building, Self.buildingKey) }
        return building
    }

    /// Settings → Office → Building: what comes first when a department is full, and how long empty floors stay.
    @discardableResult
    public func setGrowth(_ rules: GrowthRules) throws -> Building {
        var building = try building()
        building.rules = rules
        try store.setSetting(building, Self.buildingKey)
        return building
    }

    /// How an employee is drawn. It changes the desk between a chair and a dock, and nothing else.
    @discardableResult
    public func setLook(_ look: Look, for worker: String) throws -> Building {
        var building = try building()
        building.setLook(look, for: worker)
        try store.setSetting(building, Self.buildingKey)
        return building
    }
}

extension TaskRecord {
    /// Who has it: the employee, or the role before anyone started.
    var who: String { employeeId ?? role }
}
