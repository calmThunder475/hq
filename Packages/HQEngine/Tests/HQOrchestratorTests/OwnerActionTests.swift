import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Synchronization
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// The inspector's buttons: a message to someone at work, Pause, Resume and Stop.
@Suite("What the owner does to one task")
struct OwnerActionTests {
    /// The first run of `t1` hangs until it's stopped; every other run is the desk's.
    final class SlowStart: AgentAdapter {
        let desk: Desk
        let hangs = Mutex(true)

        init(_ desk: Desk) { self.desk = desk }

        func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
            let first = hangs.withLock { hangs in
                defer { if request.task == "t1" { hangs = false } }
                return hangs && request.task == "t1"
            }
            guard first else { return desk.start(request, gate: gate) }
            let (events, continuation) = AsyncStream.makeStream(of: AgentEvent.self)
            return AgentRun(sessionID: "first", events: events) {
                continuation.yield(.exited(status: 143))
                continuation.finish()
            }
        }
    }

    /// The goal with t1's run live, and its `advance` going on.
    struct AtWork { let desk: Desk, office: Orchestrator, moving: Task<GoalProgress, any Error> }

    static func working() async throws -> AtWork {
        let desk = Desk(try World()) { NotesGoal.done($0, $1) }
        let office = desk.world.orchestrator(SlowStart(desk), config: NotesGoal.config(desk.world))
        try await office.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
        let moving = Task { try await office.advance("g1") }
        while !office.pulses.contains(where: { $0.task == "t1" }) { try await Task.sleep(for: .milliseconds(5)) }
        return AtWork(desk: desk, office: office, moving: moving)
    }

    @Test(.timeLimit(.minutes(1))) func aMessageReachesSomeoneAtWork() async throws {
        let work = try await Self.working(), (desk, office, moving) = (work.desk, work.office, work.moving)
        try await office.send("Look at Bear too.", goal: "g1", task: "t1")
        guard case .readyToMerge = try await moving.value else { Issue.record("not finished"); return }
        let second = try #require(desk.sent("t1").first)
        #expect(second.resume?.sessionID == "first", "the same session goes on")
        #expect(second.resume?.note.hasPrefix("The owner says:\nLook at Bear too.") == true)
        #expect(desk.sent("t1").count == 1, "once")
        let kinds = try desk.world.store.events(goal: "g1").map(\.kind)
        #expect(kinds.contains("task.message") && !kinds.contains("task.retry"), "a message isn't a crash")
        await #expect(throws: Orchestrator.MessageProblem.finished) {
            try await office.send("Hello?", goal: "g1", task: "t1")
        }
    }

    @Test(.timeLimit(.minutes(1))) func aPausedTaskReadsTheMessageWhenItGoesOn() async throws {
        let work = try await Self.working(), (desk, office, moving) = (work.desk, work.office, work.moving)
        try await office.pause(goal: "g1", task: "t1")
        _ = try await moving.value
        try await office.send("First.", goal: "g1", task: "t1")
        try await office.send("Second.", goal: "g1", task: "t1")
        _ = try await office.advance("g1")
        #expect(desk.sent("t1").isEmpty, "still paused")
        try await office.unpause(goal: "g1", task: "t1")
        _ = try await office.advance("g1")
        #expect(desk.sent("t1").first?.resume?.note.hasPrefix("The owner says:\nFirst.\nSecond.") == true)
    }

    @Test(.timeLimit(.minutes(1))) func stopEndsTheRunAndAsksWhatNext() async throws {
        let work = try await Self.working(), (desk, office, moving) = (work.desk, work.office, work.moving)
        try await office.stop(goal: "g1", task: "t1")
        #expect(try await moving.value == .waiting(["t1": .blocked(.decision)]))
        _ = try await office.advance("g1")
        #expect(desk.sent("t1").isEmpty, "nothing starts by itself")
        let card = try #require(
            try desk.world.store.read { try QuestionRecord.filter(Column("task_id") == "t1").fetchAll($0) }.first)
        #expect(card.question == "You stopped this task." && card.state == "pending")
        await #expect(throws: Orchestrator.MessageProblem.waitsForAnswer) {
            try await office.send("Hello?", goal: "g1", task: "t1")
        }
        try await office.answerQuestion(card.id, answer: Card.again)
        guard case .readyToMerge = try await office.advance("g1") else { Issue.record("not finished"); return }
        #expect(desk.sent("t1").count == 1)
    }

    @Test func aMessageNeedsSomeoneToReadIt() async throws {
        let desk = Desk(try World()) { NotesGoal.done($0, $1) }
        let office = desk.world.orchestrator(desk, config: NotesGoal.config(desk.world))
        try await office.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
        await #expect(throws: Orchestrator.MessageProblem.inMeeting) {
            try await office.send("Hi", goal: "g1", task: "plan")
        }
        await #expect(throws: Orchestrator.MessageProblem.notStarted) {
            try await office.send("Hi", goal: "g1", task: "t1")
        }
        await #expect(throws: Orchestrator.MessageProblem.empty) { try await office.send(" ", goal: "g1", task: "t1") }
    }
}
