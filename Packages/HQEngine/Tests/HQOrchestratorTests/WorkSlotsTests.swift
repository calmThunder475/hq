import Foundation
import HQModel
import HQTestSupport
import Testing

@testable import HQOrchestrator

@Suite("Working slots")
struct WorkSlotsTests {
    let clock = TestClock()

    func ask(_ project: String, _ task: String, role: String = "backend-developer", order: Int = 3) -> WorkSlots.Ask {
        .init(goal: project, task: task, role: role, project: project, order: order)
    }

    @Test func theCapIsForEveryGoalTogether() async throws {
        let slots = WorkSlots(cap: 3, clock: clock)
        for goal in ["g1", "g2"] { await slots.ask((1...3).map { ask(goal, "t\($0)") }) }
        let queue = await slots.queue()
        #expect(queue.seated.count == 3 && queue.waiting.count == 3 && queue.freeSlots == 0)
        #expect(queue.waiting.map(\.onlyForSlot) == [true, true, true])
        await slots.give(back: try #require(queue.seated.first))
        #expect(await slots.queue().seated.last?.goal == "g2", "the next free slot is the other project's")
    }

    @Test func anEmployeeDoesOneTaskAtATimeUntilACopyArrives() async throws {
        let slots = WorkSlots(cap: 3, clock: clock, staff: ["backend-developer": ["backend-developer"]])
        await slots.ask([ask("g1", "t1"), ask("g1", "t2")])
        var queue = await slots.queue()
        #expect(queue.seated.map(\.employee) == ["backend-developer"])
        #expect(queue.waiting.map(\.onlyForSlot) == [false], "it waits for a person, not for a slot")
        await slots.setStaff(["backend-developer": ["backend-developer", "backend-developer-2"]])
        let seat = await slots.seat(goal: "g1", task: "t2")
        #expect(seat?.employee == "backend-developer-2")
        queue = await slots.queue()
        #expect(queue.waiting.isEmpty)
    }

    @Test func aTaskGoesBackToWhoDidItBefore() async throws {
        let slots = WorkSlots(
            cap: 3, clock: clock, staff: ["backend-developer": ["backend-developer", "backend-developer-2"]])
        var again = ask("g1", "t1")
        again.preferred = "backend-developer-2"
        await slots.ask([again])
        #expect(await slots.seat(goal: "g1", task: "t1")?.employee == "backend-developer-2")
    }

    @Test func theHardTaskGetsThePersonWithTheScores() async throws {
        let slots = WorkSlots(
            cap: 3, clock: clock, staff: ["backend-developer": ["backend-developer", "backend-developer-2"]])
        var hard = ask("g1", "hard", order: 4)
        hard.isHard = true
        await slots.ask([ask("g1", "easy"), hard])
        #expect(await slots.seat(goal: "g1", task: "easy")?.employee == "backend-developer-2")
        #expect(await slots.seat(goal: "g1", task: "hard")?.employee == "backend-developer")
    }

    @Test("Slots are shared 3 to 2 to 1 by priority", arguments: [1, 3])
    func fairShare(cap: Int) async throws {
        let slots = WorkSlots(cap: cap, clock: clock)
        await slots.setPriorities(["high": .high, "normal": .normal, "low": .low])
        for index in 0..<60 { await slots.ask(["low", "normal", "high"].map { ask($0, "t\(index)") }) }
        var served: [String: Int] = [:]
        for _ in 0..<60 {
            let seat = try #require(await slots.queue().seated.first)
            served[seat.project, default: 0] += 1
            await slots.give(back: seat)
        }
        for (project, share) in [("high", 30), ("normal", 20), ("low", 10)] {
            #expect(abs((served[project] ?? 0) - share) <= 1, "\(served)")
        }
    }

    @Test func aProjectThatWaitedHalfAnHourGoesNext() async throws {
        let slots = WorkSlots(cap: 1, clock: clock)
        await slots.setPriorities(["high": .high, "low": .low])
        await slots.ask((0..<20).map { ask("high", "t\($0)") } + (0..<20).map { ask("low", "t\($0)") })
        var order: [String] = []
        for _ in 0..<8 {
            let seat = try #require(await slots.queue().seated.first)
            order.append(seat.project)
            clock.advance(by: .seconds(16 * 60))
            await slots.give(back: seat)
        }
        // By share alone low would get one turn in four; it never waits more than two 16-minute turns.
        for start in 0..<(order.count - 3) { #expect(order[start..<(start + 4)].contains("low"), "\(order)") }
    }

    @Test func withdrawnTasksLeaveTheQueue() async throws {
        let slots = WorkSlots(cap: 1, clock: clock)
        await slots.ask([ask("g1", "t1"), ask("g1", "t2"), ask("g2", "t1")])
        let waiting = Task { await slots.seat(goal: "g1", task: "t2") }
        await Task.yield()
        await slots.withdraw(goal: "g1")
        #expect(await waiting.value == nil)
        #expect(await slots.queue().waiting.map(\.goal) == ["g2"])
        #expect(await slots.seat(goal: "g1", task: "t2") == nil, "asking late gets the same answer")
    }

    @Test func pausingStartsLetsNothingWait() async throws {
        let world = try World()
        let orchestrator = world.orchestrator(world.fake(try .bundled("happy")))
        await orchestrator.slots.ask([ask("g1", "t1"), ask("g1", "t2"), ask("g1", "t3"), ask("g1", "t4")])
        #expect(await orchestrator.slots.queue().waiting.count == 1)
        await orchestrator.pauseNewStarts("a reason")
        #expect(await orchestrator.slots.queue().waiting.isEmpty)
    }

    /// Four builds for one developer, on the staff list: each run names who did it, and nobody does two at once.
    @Test func aGoalWithAStaffListRunsOneTaskPerPerson() async throws {
        let world = try World()
        var config = OrchestratorConfig()
        config.employees = Dictionary(uniqueKeysWithValues: config.hiredRoles.map { ($0, [$0]) })
        config.employees?["backend-developer"]?.append("backend-developer-2")
        let plan = Shapes.planRun(try Shapes.planText(Shapes.mediumPlan(builds: 4)))
        let orchestrator = world.orchestrator(world.fake(try Shapes.scenario([plan])), config: config)
        try await orchestrator.createGoal(id: "g1", title: "Four", prompt: "Make four files", kind: .none)
        var progress = try await orchestrator.advance("g1")
        if progress == .awaitingPlanApproval {
            try await orchestrator.approvePlan("g1")
            progress = try await orchestrator.advance("g1")
        }
        guard case .readyToMerge = progress else { return #expect(Bool(false), "\(progress)") }
        let builds = try world.store.tasks(goal: "g1").filter { $0.phase == .build }
        #expect(Set(builds.compactMap(\.employeeId)) == ["backend-developer", "backend-developer-2"])
        #expect(await orchestrator.slots.queue().seated.isEmpty, "every slot was given back")
    }
}
