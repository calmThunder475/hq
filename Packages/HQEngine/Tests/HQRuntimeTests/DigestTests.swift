import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQRuntime

/// The morning digest (CEO E2): what it says, and that it comes once for each time the owner was away.
@Suite("Morning digest")
struct DigestTests {
    /// Away from `left` to `now`; `before` is a time when the owner was still there.
    struct Night {
        let rig: OfficeRig
        let now: Date
        var left: Date { now.addingTimeInterval(-8 * 3600) }
        var during: Date { now.addingTimeInterval(-3600) }
        var before: Date { now.addingTimeInterval(-9 * 3600) }

        init() throws {
            rig = try OfficeRig()
            now = rig.office.store.now()
            let made = before
            try write { db in
                try GoalRecord(
                    id: "g1", title: "Coffee shop", prompt: "p", workspaceKind: .none, state: .running, createdAt: made,
                    updatedAt: made
                ).insert(db)
                for task in TwoTaskGoal.plan.tasks { try TaskRecord(goalId: "g1", task: task, at: made).insert(db) }
            }
        }

        func write(_ change: @Sendable (Database) throws -> Void) throws { try rig.office.store.write(change) }

        func event(_ kind: String, _ task: String? = nil, at date: Date) throws {
            _ = try rig.office.store.append(EventRecord(timestamp: date, kind: kind, goalId: "g1", taskId: task))
        }

        func approval(at date: Date) throws {
            try write {
                try ApprovalRecord(
                    id: "a1", sessionId: "s", goalId: "g1", taskId: "b1", tool: "Bash", summary: "npm install",
                    inputHash: "x", rule: nil, createdAt: date
                ).insert($0)
            }
        }

        func digest(slept: Bool = false) async throws -> Digest? {
            try await rig.office.digest(since: left, until: now, sleptAtWork: slept)
        }
    }

    @Test func nothingHappenedSaysNothing() async throws {
        let night = try Night()
        #expect(try await night.digest() == nil)
        try night.event("task.done", "b1", at: night.during)
        #expect(try await night.digest() == nil, "work that simply goes on")
        try night.event("goal.ready_to_merge", at: night.before)
        try night.approval(at: night.before)
        #expect(try await night.digest() == nil, "the owner had seen these")
        await night.rig.tearDown()
    }

    @Test func aCardThatCameIsNews() async throws {
        let night = try Night()
        try night.approval(at: night.during)
        #expect(try await night.digest()?.body == "1 waiting for you.")
        await night.rig.tearDown()
    }

    @Test func everythingAtOnce() async throws {
        let night = try Night(), during = night.during, store = night.rig.office.store
        try night.event("goal.ready_to_merge", at: during)
        try night.approval(at: during)
        try night.event("task.failed", "b1", at: during)
        try night.event("task.blocked", "b1", at: during)
        try night.event("task.asleep", "b1", at: during)
        try night.write { db in
            var task = try #require(try TaskRecord.fetchOne(db, key: ["goal_id": "g1", "id": "b1"]))
            task.set(.failed, at: during)
            try task.update(db)
            for topic in [DecisionTopic.question, .question, .temporaryStaff] {
                let row = DecisionRecord(topic: topic, question: "q", choice: "c", why: "w", rule: "r", at: during)
                try store.insert(row, db)
            }
            var usage = UsageRecord(
                timestamp: during, goalId: "g1", sessionId: nil, inputTokens: 1000, outputTokens: 200,
                cacheWriteTokens: 0, cacheReadTokens: 0, toolCalls: 3)
            try usage.insert(db)
        }
        let digest = try #require(try await night.digest(slept: true))
        #expect(
            digest.body
                == "1 Report ready, 1 waiting for you, 1 task stuck. Your usage limit stopped work for a while. "
                + "Work paused while the Mac slept. The CEO decided for you: 2 questions, 1 hire. "
                + "\(1200.formatted(.number.notation(.compactName))) tokens used.")
        await night.rig.tearDown()
    }

    // MARK: When

    static let start = Date(timeIntervalSince1970: 1_782_400_000)
    static func later(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    @Test func onlyAnUnattendedHourCounts() {
        var watch = AwayWatch(since: Self.start)
        let at59 = watch.ownerIsHere(at: Self.later(59))
        #expect(at59 == nil)
        let at118 = watch.ownerIsHere(at: Self.later(118))
        #expect(at118 == nil, "59 minutes after the last sign")
        let at178 = watch.ownerIsHere(at: Self.later(178))
        #expect(at178 == DateInterval(start: Self.later(118), end: Self.later(178)))
        let at179 = watch.ownerIsHere(at: Self.later(179))
        #expect(at179 == nil, "once")
    }

    /// The night shift ends, the Mac wakes, the owner unlocks it and clicks: one digest.
    @Test func atMostOneForEachPeriod() {
        var watch = AwayWatch(since: Self.start)
        let at400 = watch.moment(at: Self.later(400))
        #expect(at400 != nil)
        let at401 = watch.moment(at: Self.later(401))
        #expect(at401 == nil)
        let at420 = watch.ownerIsHere(at: Self.later(420))
        #expect(at420 == nil)
        let at481 = watch.ownerIsHere(at: Self.later(481))
        #expect(at481 != nil, "the next period has its own")
    }

    @Test func aNightWithoutNewsLeavesTheMorningItsDigest() throws {
        var watch = AwayWatch(since: Self.start)
        let told = watch.moment(at: Self.later(400))
        let night = try #require(told)
        watch.nothingToTell(night)
        let morning = watch.ownerIsHere(at: Self.later(500))
        #expect(morning?.start == Self.start)
    }
}
