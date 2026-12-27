import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQOrchestrator

/// M4: the CEO routes employees' technical questions and re-plans a build task that ran out of review rounds.
/// Only the CEO has a card here, so the other runs keep the scenarios' tools.
@Suite("The CEO in a running goal")
struct CEOTests {
    static let ceoOnly: StaffLibrary = {
        var staff = StaffLibrary()
        staff.cards["ceo"] = RoleCardRunTests.staff.cards["ceo"]
        return staff
    }()

    static func question(_ kind: String) -> Scenario.Script {
        let block =
            #"{"question": "Should the greeting use the existing Strings helper?", "#
            + #""options": [{"label": "Yes"}, {"label": "No"}], "recommended": "Yes", "kind": "\#(kind)"}"#
        return Scenario.Script(
            match: .init(purpose: .work, task: "t2", resume: false),
            steps: Shapes.opening(OrchestratorConfig.workTools) + [
                Shapes.result("I need one answer first.\n\n```hq-question\n\(block)\n```")
            ])
    }

    static func meeting(_ role: String, _ text: String, occurrence: Int? = nil) -> Scenario.Script {
        Scenario.Script(
            match: .init(purpose: .meeting, role: role, occurrence: occurrence),
            steps: Shapes.opening(OrchestratorConfig.readTools) + [Shapes.result(text)])
    }

    static func review(_ verdict: String, occurrence: Int? = nil) -> Scenario.Script {
        Scenario.Script(
            match: .init(purpose: .review, task: "t2", occurrence: occurrence),
            steps: Shapes.opening(OrchestratorConfig.readTools) + [
                Shapes.result(
                    "Reviewed.\n\n```hq-verdict\n{\"verdict\": \"\(verdict)\", \"notes\": \"Missing tests.\"}\n```")
            ])
    }

    struct Ran {
        let world: World
        let adapter: RecordingAdapter
        let progress: GoalProgress
    }

    func run(_ runs: [Scenario.Script], rounds: Int = 3) async throws -> Ran {
        let world = try World()
        // The CEO's own tasks (ship) run with its card's read-only tools.
        let ship = Scenario.Script(
            match: .init(purpose: .work, role: "ceo"),
            steps: Shapes.opening(OrchestratorConfig.readTools) + [Shapes.result("Shipped.")])
        let adapter = RecordingAdapter(world.fake(try Shapes.scenario(runs + [ship])))
        var config = OrchestratorConfig()
        config.staff = Self.ceoOnly
        config.maxReviewRounds = rounds
        let orchestrator = world.orchestrator(adapter, config: config)
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        return Ran(world: world, adapter: adapter, progress: try await orchestrator.advance("g1"))
    }

    func kinds(_ world: World) throws -> [String] { try world.store.events(goal: "g1").map(\.kind) }

    func questions(_ world: World) throws -> Int { try world.store.read { try QuestionRecord.fetchCount($0) } }

    @Test func theCEOAnswersATechnicalQuestionAndTheAskerResumes() async throws {
        let route =
            "```hq-route\n{\"route\": \"answer\", \"answer\": \"Yes, use Strings.greeting.\", "
            + "\"rule\": \"the plan\"}\n```"
        let ran = try await run([Self.question("technical"), Self.meeting("ceo", route)])
        let world = ran.world
        let adapter = ran.adapter
        let progress = ran.progress
        guard case .readyToMerge = progress else {
            Issue.record("expected a Report, got \(progress)")
            return
        }
        #expect(try questions(world) == 0, "no owner card")
        #expect(try kinds(world).contains("question.routed"))
        let resumed = adapter.requests.withLock { $0 }.first { $0.task == "t2" && $0.resume != nil }
        #expect(resumed?.resume?.note.contains("The CEO answered your question:\nYes, use Strings.greeting.") == true)
    }

    @Test func aQuickQuestionGoesToAColleagueThroughTheCEO() async throws {
        let route = "```hq-route\n{\"route\": \"colleague\", \"role\": \"tech-lead\"}\n```"
        let ran = try await run([
            Self.question("technical"), Self.meeting("ceo", route), Self.meeting("tech-lead", "Yes: Strings.swift."),
        ])
        let world = ran.world
        let adapter = ran.adapter
        let progress = ran.progress
        guard case .readyToMerge = progress else {
            Issue.record("expected a Report, got \(progress)")
            return
        }
        #expect(try kinds(world).contains("question.quick"))
        let asked = adapter.requests.withLock { $0 }.first { $0.role == "tech-lead" && $0.purpose == .meeting }
        #expect(asked?.prompt.contains("Should the greeting use the existing Strings helper?") == true)
        let resumed = adapter.requests.withLock { $0 }.first { $0.task == "t2" && $0.resume != nil }
        #expect(resumed?.resume?.note.contains("Their answer:\nYes: Strings.swift.") == true)
    }

    @Test func anAnswerWithoutARuleReachesTheOwnerWithThatAnswerFirst() async throws {
        let route = "```hq-route\n{\"route\": \"answer\", \"answer\": \"No, a new one.\"}\n```"
        let ran = try await run([Self.question("product"), Self.meeting("ceo", route)])
        let world = ran.world
        let adapter = ran.adapter
        let progress = ran.progress
        guard case .waiting = progress else {
            Issue.record("expected waiting, got \(progress)")
            return
        }
        #expect(adapter.requests.withLock { $0 }.contains { $0.purpose == .meeting })
        let card = try #require(try world.store.read { try QuestionRecord.fetchOne($0) })
        #expect(card.recommended == "No")
        let options = try JSONDecoder().decode([HQQuestion.Option].self, from: Data(card.optionsJson.utf8))
        #expect(options.first?.label == "No", "the CEO's recommendation is the first button")
        #expect(try world.store.decisions().allSatisfy { $0.topic == .plan })
    }

    @Test func theCEOSendsAQuestionOnToTheOwner() async throws {
        let route = "```hq-route\n{\"route\": \"owner\"}\n```"
        let ran = try await run([Self.question("technical"), Self.meeting("ceo", route)])
        let world = ran.world
        let progress = ran.progress
        guard case .waiting = progress else {
            Issue.record("expected waiting, got \(progress)")
            return
        }
        #expect(try questions(world) == 1)
    }

    @Test func aTaskOutOfRoundsIsReplannedOnceAndThenTheOwnerDecides() async throws {
        let retry = "```hq-replan\n{\"decision\": \"retry\", \"instructions\": \"Add a test for the greeting.\"}\n```"
        let ran = try await run(
            [Self.review("fail", occurrence: 1), Self.meeting("ceo", retry)], rounds: 1)
        let world = ran.world
        let adapter = ran.adapter
        let progress = ran.progress
        guard case .readyToMerge = progress else {
            Issue.record("expected a Report, got \(progress)")
            return
        }
        #expect(try kinds(world).filter { $0 == "task.replanned" }.count == 1)
        let again = adapter.requests.withLock { $0 }.filter { $0.task == "t2" && $0.purpose == .work }.last
        #expect(again?.prompt.contains("The CEO re-planned this task. Do this:\nAdd a test") == true)

        let second = try await run([Self.review("fail"), Self.meeting("ceo", retry)], rounds: 1)
        let stuck = second.world
        let blocked = second.progress
        guard case .waiting = blocked else {
            Issue.record("expected waiting, got \(blocked)")
            return
        }
        #expect(try kinds(stuck).filter { $0 == "task.replanned" }.count == 1, "one retry per task")
        #expect(try stuck.task("g1", "t2").taskState == .blocked(.decision))
    }

    @Test func theCEOCanAskTheOwnerInsteadOfRetrying() async throws {
        let ask = "```hq-replan\n{\"decision\": \"owner\", \"question\": \"Drop the tests requirement?\"}\n```"
        let ran = try await run([Self.review("fail"), Self.meeting("ceo", ask)], rounds: 1)
        let world = ran.world
        let progress = ran.progress
        guard case .waiting = progress else {
            Issue.record("expected waiting, got \(progress)")
            return
        }
        let task = try world.task("g1", "t2")
        #expect(task.taskState == .blocked(.decision))
        #expect(task.detail?.hasPrefix("The CEO asks: Drop the tests requirement?") == true)
    }

    @Test func lessonsReachTheNotesAndLaterRunsPrompts() async throws {
        let lessons =
            "Done.\n\n```hq-lessons\n{\"mine\": [\"Commit after each file.\"], "
            + "\"workspace\": [\"Greetings live in work/.\"]}\n```"
        let build = Scenario.Script(
            match: .init(purpose: .work, task: "t2"),
            steps: Shapes.opening(OrchestratorConfig.workTools) + [
                Shapes.write(100, "work/t2.txt", "hello"), Shapes.commit(200, "Add greeting"), Shapes.result(lessons),
            ])
        let ran = try await run([build])
        guard case .readyToMerge = ran.progress else {
            Issue.record("expected a Report, got \(ran.progress)")
            return
        }
        let notes = MemoryNotes(dataRoot: ran.world.paths.dataRoot)
        #expect(notes.entries(notes.role("backend-developer")) == ["Commit after each file."])
        #expect(notes.entries(notes.workspace("project:default")) == ["Greetings live in work/."])
        let later = ran.adapter.requests.withLock { $0 }.first { $0.task == "t3" }
        #expect(later?.limits?.systemPrompt?.contains("- Greetings live in work/.") == true)
        #expect(later?.limits?.systemPrompt?.contains("Commit after each file.") == false, "another role's notes")
    }
}
