import Foundation
import GRDB
import HQAdapters
import HQBuilding
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQCompany
@testable import HQRuntime

@Suite("What the office shows")
struct OfficeSceneTests {
    let now = Date(timeIntervalSince1970: 1_766_000_000)

    private func goal(_ id: String, _ state: GoalState) -> GoalRecord {
        GoalRecord(
            id: id, title: "Goal \(id)", prompt: "x", workspaceKind: .none, state: state, createdAt: now, updatedAt: now
        )
    }

    private func task(_ id: String, _ role: String, _ state: TaskState, goal: String = "g1") -> TaskRecord {
        var record = TaskRecord(
            goalId: goal,
            task: PlanTask(
                id: id, role: role, title: "Task \(id)", instructions: "x", doneWhen: [.review("ok")], phase: .build),
            at: now)
        (record.state, record.blockedReason) = state.storage
        return record
    }

    /// R1: parcels, the Inbox's items and the menu bar's number are one list, for any mix, before and after each answer.
    @Test func oneListOfWhatWaitsForTheOwner() async throws {
        let rig = try OfficeRig(), now = now
        var random = SystemRandomNumberGenerator()
        let perGoal = OwnerItem.Kind.allCases.filter { $0 != .training }
        let kinds = (0..<18).map { _ in perGoal.randomElement(using: &random) ?? .plan }
        let goals = kinds.enumerated().map { index, kind in
            let states: [OwnerItem.Kind: GoalState] = [
                .plan: .awaitingApproval, .report: .readyToMerge, .budget: .budgetPaused,
            ]
            return goal("g\(index)", states[kind] ?? .running)
        }
        let tasks = kinds.indices.map { task("t1", "tech-lead", .blocked(.question), goal: "g\($0)") }
        try rig.office.store.write { db in
            for goal in goals { try goal.insert(db) }
            for (index, kind) in kinds.enumerated() {
                try tasks[index].insert(db)
                if kind == .question {
                    try QuestionRecord(
                        id: "q\(index)", sessionId: "", goalId: "g\(index)", taskId: "t1", question: "Which?",
                        optionsJson: "[]", recommended: nil, kind: "technical", createdAt: now
                    ).insert(db)
                }
                if kind == .heldCall {
                    try ApprovalRecord(
                        id: "a\(index)", sessionId: "s", goalId: "g\(index)", taskId: "t1", tool: "Bash",
                        summary: "npm install", inputHash: "x", rule: nil, createdAt: now
                    ).insert(db)
                }
            }
        }
        try rig.office.store.setSetting(TrainingBook.Window(until: now), TrainingBook.openKey)
        for answered in 0...kinds.count {
            let snapshot = try await rig.office.snapshot(), scene = try await rig.office.scene()
            let left = kinds.count - answered + 1  // and the Training report
            #expect(snapshot.items.count == left && scene.parcels.map(\.id) == snapshot.items.map(\.id))
            #expect(scene.shelf.parcels.count + scene.shelf.more == left)
            #expect(snapshot.statusLine.contains("\(left) waiting"))
            let cards = try await rig.office.questions().count + snapshot.approvals.count
            #expect(cards == snapshot.items.filter { $0.kind == .question || $0.kind == .heldCall }.count)
            guard answered < kinds.count else { break }
            try rig.office.store.write { db in
                try db.execute(
                    sql: "UPDATE questions SET state = 'answered' WHERE goal_id = ?", arguments: ["g\(answered)"])
                try db.execute(
                    sql: "UPDATE approvals SET state = 'allowed' WHERE goal_id = ?", arguments: ["g\(answered)"])
                try db.execute(sql: "UPDATE goals SET state = 'merged' WHERE id = ?", arguments: ["g\(answered)"])
            }
        }
        #expect(try await rig.office.snapshot().items.map(\.kind) == [.training])
        try await rig.office.closeTrainingReport()
        #expect(try await rig.office.snapshot().statusLine == "Office is quiet")
        await rig.tearDown()
    }

    @Test func jobsMeetingsHandoversAndErrorsComeFromTheRecords() async throws {
        let rig = try OfficeRig(), now = now
        let tasks = [
            task("t1", "tech-lead", .done), task("t2", "backend-developer", .working),
            task("t3", "qa-engineer", .planned), task("t4", "ui-ux-designer", .blocked(.git)),
        ]
        let running = goal("g1", .running), planning = goal("g2", .planning), dropped = goal("g3", .discarded)
        try rig.office.store.write { db in
            for goal in [running, planning, dropped] { try goal.insert(db) }
            for task in tasks { try task.insert(db) }
            for (task, after) in [("t2", "t1"), ("t3", "t2")] {
                try TaskEdgeRecord(goalId: "g1", taskId: task, afterTaskId: after, kind: "depends").insert(db)
            }
            try SessionRecord(
                id: "s1", goalId: "g1", taskId: "t2", purpose: "work", attempt: 1, resumed: false, startedAt: now
            ).insert(db)
        }
        for (kind, payload) in [
            ("meeting.started", #"{"attendees":"backend-developer, tech-lead"}"#),
            ("run.ended", #"{"outcome":"crashed (1)","role":"backend-developer","mishap":true}"#),
            ("run.ended", #"{"outcome":"finished","role":"tech-lead"}"#),
        ] {
            try rig.office.store.append(
                EventRecord(timestamp: now, kind: kind, payload: payload, goalId: "g1", taskId: "t2", sessionId: "s1"))
        }
        let scene = try await rig.office.scene()
        #expect(scene.jobs.map(\.worker) == ["backend_developer", "qa_engineer", "ui_ux_designer", "ceo"])
        #expect(scene.jobs.map(\.state) == [.working, .planned, .stuck, .working])
        #expect(scene.handovers.map(\.id) == ["g1/t1>t2"], "t3 hasn't begun")
        #expect(scene.meetings.map(\.workers) == [["ceo", "backend_developer", "tech_lead"]])
        #expect(scene.mishaps.map(\.worker) == ["backend_developer"])
        #expect(scene.shipped.isEmpty && scene.lights.isEmpty)
        try rig.office.store.append(
            EventRecord(timestamp: now, kind: "meeting.held", goalId: "g1", taskId: "t2", sessionId: "s1"))
        #expect(try await rig.office.scene().meetings.isEmpty)
        await rig.tearDown()
    }

    /// The whole demo, watched: its runs move people but light no lamp, and its held call is a parcel.
    @Test func theDemoIsShownButLightsNothing() async throws {
        let rig = try OfficeRig()
        try await rig.office.launch()
        async let demo = rig.office.runDemo()
        var worked = false
        for _ in 0..<400 {
            let scene = try await rig.office.scene()
            worked = worked || scene.runs.contains { $0.recorded }
            #expect(scene.lights.isEmpty)
            if !scene.parcels.isEmpty { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try await demo
        #expect(worked)
        #expect(try await rig.office.scene().parcels.map(\.kind) == [.heldCall])
        await rig.tearDown()
    }

    @Test func aPulseFollowsTheLastEvent() {
        var pulse = RunPulse(session: "s", goal: "g", task: "t", role: "tech-lead", purpose: .work, heard: now)
        func hear(_ event: AgentEvent) -> OfficeScene.Run {
            pulse.hear(event, at: now)
            return Office.run(pulse)
        }
        #expect(hear(.toolStart(id: "1", name: "Read", summary: "")).activity == .reading)
        #expect(hear(.toolStart(id: "2", name: "Bash", summary: "")).activity == .typing)
        #expect(hear(.toolResult(id: "1", isError: true, summary: "")).toolRunning)
        #expect(!hear(.toolResult(id: "2", isError: false, summary: "")).toolRunning)
        #expect(hear(.other("system/thinking_tokens")).activity == .thinking)
        #expect(hear(.text("Done")).activity == .typing)
        #expect(hear(.other("tool_progress")).status == .running)
        pulse.isHeld = true
        #expect(hear(.other("tool_progress")).status == .waiting)
    }

    @Test func theBuildingIsSavedAndALookIsOnlyALook() async throws {
        let rig = try OfficeRig(staff: EvalTests.repo)
        let building = try await rig.office.building()
        #expect(Set(building.workers.keys) == Set(rig.office.staff.cards.keys.map(Roster.key)))
        #expect(building.workers["tech_lead"]?.look == .human)
        let changed = try await rig.office.setLook(.toolbot, for: "tech_lead")
        #expect(try await rig.office.building() == changed)
        let desk = try #require(changed.desk(of: "tech_lead"))
        #expect(changed.fixture(desk.zone, desk.seat) == .dock && desk == building.desk(of: "tech_lead"))
        #expect(rig.office.orchestrator.hiredRoles == Set(rig.office.staff.cards.keys))
        let rules = GrowthRules(first: .levels, maximumLength: 1.5, daysBeforeRemoval: 30)
        #expect(try await rig.office.setGrowth(rules).rules == rules)
        let kept = try await rig.office.building()
        #expect(kept.rules == rules && kept.seats == changed.seats)
        await rig.tearDown()
    }
}
