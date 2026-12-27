import Darwin
import Foundation
import GRDB
import HQAdapters
import HQCanary
import HQGit
import HQHookKit
import HQModel
import HQOrchestrator
import HQStore
import Testing

@testable import HQRuntime

/// The trial list's goal rows, status line and Usage page (trial-run findings 6 and 7).
@Suite("The trial list")
struct TrialListTests {
    /// Trial-run finding 6: the goal row lists its tasks in plan order and says why it isn't moving.
    @Test func aStalledGoalListsItsTasksAndWhy() async throws {
        let rig = try OfficeRig()
        func task(_ id: String, _ deps: [String]) -> PlanTask {
            PlanTask(
                id: id, role: "backend-developer", title: "Task \(id)", instructions: "x", dependsOn: deps,
                doneWhen: [.review("ok")], size: .small, phase: .build, skill: nil, touches: [])
        }
        let plan = Plan(size: .medium, ui: false, tasks: [task("t1", []), task("t2", ["t1"]), task("t3", ["t2"])])
        let json = String(bytes: try JSONEncoder().encode(plan), encoding: .utf8)
        let now = Date(timeIntervalSince1970: 0)
        try rig.office.store.write { db in
            try GoalRecord(
                id: "g1", title: "Stuck", prompt: "x", workspaceKind: .none, state: .running, size: .medium,
                planJson: json, createdAt: now, updatedAt: now
            ).insert(db)
            for (index, planned) in plan.tasks.reversed().enumerated() {
                var record = TaskRecord(goalId: "g1", task: planned, at: now.addingTimeInterval(Double(index)))
                if planned.id == "t1" { (record.state, record.blockedReason) = TaskState.paused.storage }
                try record.insert(db)
            }
        }
        let goal = try #require(try await rig.office.goals().first)
        #expect(goal.tasks.map(\.id) == ["t1", "t2", "t3"])
        #expect(goal.stateLine == "Not moving · 0 of 3 tasks done")
        #expect(goal.problem == "Waiting: t1 paused, 2 tasks depend on it")
        #expect(goal.tasks[1].line(among: goal.tasks) == "Waiting for t1")
        await rig.tearDown()
    }

    /// Trial-run finding 7: never "Office is quiet" while a goal is under way, and the Usage page has numbers.
    @Test func theStatusLineCountsGoalsAndAsksAndUsageIsPerGoal() async throws {
        let asked = OwnerItem(id: "a", kind: .question, goal: "g", role: "ceo", title: "Which one?")
        #expect(OfficeSnapshot().statusLine == "Office is quiet")
        #expect(OfficeSnapshot(goals: 1).statusLine == "1 goal under way")
        #expect(OfficeSnapshot(working: 2, goals: 1, items: [asked]).statusLine == "2 working · 1 waiting")
        let rig = try OfficeRig()
        let now = Date(timeIntervalSince1970: 0)
        try rig.office.store.write { db in
            try GoalRecord(
                id: "g1", title: "Busy", prompt: "x", workspaceKind: .none, state: .running, createdAt: now,
                updatedAt: now
            ).insert(db)
            for calls in [3, 4] {
                var usage = UsageRecord(
                    timestamp: now, goalId: "g1", sessionId: "s", inputTokens: 10, outputTokens: 5,
                    cacheWriteTokens: 1, cacheReadTokens: 100, toolCalls: calls)
                try usage.insert(db)
            }
        }
        let snapshot = try await rig.office.snapshot()
        #expect(snapshot.statusLine == "1 goal under way")
        let usage = try await rig.office.usage()
        #expect(
            usage == [
                GoalUsage(
                    id: "g1", title: "Busy", runs: 2, toolCalls: 7, inputTokens: 20, outputTokens: 10,
                    cacheReadTokens: 200, cacheWriteTokens: 2)
            ])
        await rig.tearDown()
    }

    /// Trial-run finding 10: a goal given while new work is paused starts by itself once it isn't, and so (finding
    /// 14) does every goal that was under way; a finished one stays as it is.
    @Test func unfinishedGoalsMoveOnWhenWorkCanStart() async throws {
        let rig = try OfficeRig()
        func inputs(_ canary: CLIReadiness) -> ReadinessInputs {
            ReadinessInputs(
                cli: URL(filePath: "/usr/bin/false"), version: "9.9.9", authStatusJSON: #"{"loggedIn":true}"#,
                gstackVersion: "1", listenerProblem: nil, canary: canary, freeGigabytes: 100)
        }
        await rig.office.apply(inputs(.needsCanary(version: "9.9.9")))
        let id = try await rig.office.startGoal(title: "Wait for it", prompt: "Write hello.txt.")
        _ = await rig.office.settle(id)
        let queued = try #require(try await rig.office.goals().first)
        #expect(queued.stateLine == "Queued")
        #expect(queued.problem?.contains("Claude Code 9.9.9 is new to HQ") == true)
        let now = Date(timeIntervalSince1970: 0)
        try rig.office.store.write { db in
            try GoalRecord(
                id: "old", title: "Old", prompt: "x", workspaceKind: .none, state: .planning, createdAt: now,
                updatedAt: now
            ).insert(db)
            try SessionRecord(
                id: "s-old", goalId: "old", taskId: "plan", purpose: "plan", attempt: 1, resumed: false, startedAt: now
            ).insert(db)
            try GoalRecord(
                id: "done", title: "Done", prompt: "x", workspaceKind: .none, state: .merged, createdAt: now,
                updatedAt: now
            ).insert(db)
        }
        #expect(try await rig.office.unfinishedGoals() == ["old", id])

        await rig.office.apply(inputs(.tolerant(version: "9.9.9")))
        var runs = 0
        for _ in 0..<100 where runs == 0 {
            try await Task.sleep(for: .milliseconds(50))
            runs = try rig.office.store.read { db in
                try SessionRecord.filter(Column("goal_id") == id).fetchCount(db)
                    * SessionRecord
                    .filter(Column("goal_id") == "old").fetchCount(db) / 2
            }
        }
        #expect(runs > 0, "both goals' planning runs began")
        #expect(try await rig.office.goals().first { $0.id == id }?.stateLine != "Queued")
        await rig.tearDown()
    }

    /// Finding 15: a goal in Planning says which CEO run is on, since when and when it was last heard from; one that
    /// stopped says so and points at its card.
    @Test func aPlanningGoalSaysWhatIsHappening() async throws {
        let rig = try OfficeRig()
        let now = Date()
        let log = rig.root.appending(path: "plan.jsonl")
        let event = String(
            bytes: try JSONEncoder().encode(AgentEvent.other("system/thinking_tokens")), encoding: .utf8)
        let line: [String: Any] = [
            "time": now.addingTimeInterval(-3).timeIntervalSince1970, "kind": "agent.event", "payload": event ?? "",
        ]
        try JSONSerialization.data(withJSONObject: line).write(to: log)
        try rig.office.store.write { db in
            try GoalRecord(id: "g1", title: "Notes", prompt: "x", workspaceKind: .none, createdAt: now, updatedAt: now)
                .insert(db)
            var run = SessionRecord(
                id: "s1", goalId: "g1", taskId: "plan", purpose: "plan", attempt: 1, resumed: false,
                startedAt: now.addingTimeInterval(-80))
            run.logPath = log.path
            try run.insert(db)
        }
        let busy = try #require(try await rig.office.goals().first)
        #expect(busy.stateLine == "Planning…" && busy.isPlanning)
        let activity = try #require(busy.activity)
        #expect(activity.hasPrefix("CEO run 1 started at ") && activity.contains("1 min 2"))
        #expect(activity.hasSuffix("s ago: thinking."), "\(activity)")

        try rig.office.store.write { db in
            try db.execute(sql: "UPDATE sessions SET state = 'ended'")
            try QuestionRecord(
                id: "q1", sessionId: "", goalId: "g1", taskId: "plan", question: "Why", optionsJson: "[]",
                recommended: nil, kind: "plan", createdAt: now
            ).insert(db)
        }
        let stopped = try #require(try await rig.office.goals().first)
        #expect(stopped.stateLine == "Planning stopped" && stopped.problem?.contains("Inbox") == true)
        let card = try #require(try await rig.office.questions().first)
        #expect(card.about == "Notes" && card.heading == "The CEO couldn't make a plan")
        await rig.tearDown()
    }
}
