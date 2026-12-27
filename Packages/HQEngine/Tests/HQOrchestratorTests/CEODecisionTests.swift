import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// Owner change 13 (plan part 14): what the CEO decides, what it can't, and taking it back.
@Suite("The CEO's decisions")
struct CEODecisionTests {
    static func ask(_ question: String, options: [String] = [], kind: String = "product") -> String {
        let list = options.map { ["label": $0] }
        let json = (try? JSONEncoder().encode(list)).flatMap { String(bytes: $0, encoding: .utf8) } ?? "[]"
        return "One thing first.\n\n```hq-question\n"
            + "{\"question\": \"\(question)\", \"options\": \(json), \"kind\": \"\(kind)\"}\n```"
    }

    static func route(_ json: String) -> String { "```hq-route\n\(json)\n```" }

    /// The writer asks once; the CEO replies with `route`.
    static func desk(_ question: String, _ route: String) throws -> Desk {
        Desk(try World()) { desk, request in
            if request.purpose == .meeting { return route }
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 { return question }
            return NotesGoal.done(desk, request)
        }
    }

    func cards(_ desk: Desk) throws -> [QuestionRecord] {
        try desk.world.store.read { try QuestionRecord.order(Column("rowid")).fetchAll($0) }
    }

    func options(_ card: QuestionRecord) throws -> [String] {
        try JSONDecoder().decode([HQQuestion.Option].self, from: Data(card.optionsJson.utf8)).map(\.label)
    }

    func topics(_ desk: Desk) throws -> [DecisionTopic] { try desk.world.store.decisions().reversed().map(\.topic) }

    @Test func aRoutineQuestionMakesNoCardAndOneRecord() async throws {
        let answer = Self.route(#"{"route": "answer", "answer": "Two", "why": "It reads better", "rule": "the goal"}"#)
        let desk = try Self.desk(Self.ask("One page or two?", options: ["One", "Two"]), answer)
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(try cards(desk).isEmpty)
        #expect(try topics(desk) == [.plan, .question])
        let made = try #require(try desk.world.store.decisions().first)
        #expect(made.question == "One page or two?" && made.options == ["One", "Two"] && made.choice == "Two")
        #expect(made.why == "It reads better" && made.rule == "the goal")
        #expect(made.startedAt != nil && !made.canOverturn, "the writer went straight on with it")
        #expect(desk.sent("t3", .meeting).map { $0.route?.tier } == [.medium])
    }

    /// Whatever the CEO's output says, the owner's topics are the owner's, even with everything handed over.
    @Test(arguments: [
        ("Should I buy the pro plan of the font service?", "product"), ("Shall I push this to GitHub?", "technical"),
        ("May I merge it into main?", "technical"), ("Delete the old backups?", "technical"),
        ("Which password do I use?", "technical"), ("May I read files outside the workspace?", "product"),
        ("The photo's licence is unclear. Use it?", "product"), ("May I update the handbook?", "product"),
        ("Can I go on?", "access"),
    ]) func theOwnersTopicsNeverAre(_ question: String, _ kind: String) async throws {
        let sure = Self.route(#"{"route": "answer", "answer": "Yes, go ahead", "why": "Fine", "rule": "I approve it"}"#)
        let desk = try Self.desk(Self.ask(question, kind: kind), sure)
        var rights = DecisionRights()
        for topic in DecisionTopic.allCases { rights.hand(topic, toCEO: true) }
        try desk.world.store.setDecisionRights(rights)
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        #expect(progress == .waiting(["t3": .blocked(.question)]))
        let card = try #require(try cards(desk).first)
        #expect(card.state == "pending" && card.recommended == Card.ceoSuggests)
        #expect(try options(card).first == Card.ceoSuggests)
        #expect(try topics(desk) == [.plan])
    }

    /// The question is harmless, but the CEO's answer isn't.
    @Test func anAnswerThatTouchesTheOwnersTopicsIsOnlyARecommendation() async throws {
        let answer = Self.route(#"{"route": "answer", "answer": "Deploy it and see", "rule": "the goal"}"#)
        let desk = try Self.desk(Self.ask("How do I check the page?"), answer)
        let (_, progress) = try await NotesGoal.start(desk)
        #expect(progress == .waiting(["t3": .blocked(.question)]))
        #expect(try topics(desk) == [.plan])
    }

    @Test func neitherTheEngineNorTheDatabaseTakesADecisionThatIsTheOwners() throws {
        let store = try World().store
        for topic in DecisionTopic.all(.always) {
            let row = DecisionRecord(
                topic: topic, question: "q", choice: "c", why: "w", rule: "r", at: store.now())
            #expect(throws: OrchestratorError.ownersCall(topic)) { try store.write { try store.insert(row, $0) } }
            #expect(throws: (any Error).self) {
                try store.write { db in
                    var row = row
                    try row.insert(db)
                }
            }
        }
    }

    @Test func anUnsureCEOLooksAgainOnLargeAndThenTheOwnerHears() async throws {
        let unsure = Self.route(#"{"route": "owner", "recommended": "Two", "why": "They differ a lot"}"#)
        let desk = try Self.desk(Self.ask("One page or two?", options: ["One", "Two"]), unsure)
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        #expect(progress == .waiting(["t3": .blocked(.question)]))
        #expect(desk.sent("t3", .meeting).map { $0.route?.tier } == [.medium, .large])
        let card = try #require(try cards(desk).first)
        #expect(try options(card) == ["Two", "One", Card.replan.label] && card.recommended == "Two")
    }

    @Test func whatTheCEOIsUnsureAboutCanBeHandedOverToo() async throws {
        let unsure = Self.route(#"{"route": "owner", "recommended": "Two"}"#)
        let desk = try Self.desk(Self.ask("One page or two?", options: ["One", "Two"]), unsure)
        var rights = DecisionRights()
        rights.hand(.unsure, toCEO: true)
        try desk.world.store.setDecisionRights(rights)
        let (_, progress) = try await NotesGoal.start(desk)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(try topics(desk) == [.plan, .unsure])
    }

    @Test func askMeNextTimeBringsTheQuestionToTheOwner() async throws {
        let answer = Self.route(#"{"route": "answer", "answer": "Two", "rule": "the goal"}"#)
        let desk = try Self.desk(Self.ask("One page or two for the comparison?", options: ["One", "Two"]), answer)
        var rights = DecisionRights()
        rights.ask(.init(topic: .question, about: "Is the comparison one page or two?"))
        try desk.world.store.setDecisionRights(rights)
        let (_, progress) = try await NotesGoal.start(desk)
        #expect(progress == .waiting(["t3": .blocked(.question)]))
        #expect(try cards(desk).first?.recommended == "Two")
    }

    /// Finding 25's writer: the research isn't there. "Try again" is refused, so the plan changes; no card.
    @Test func missingResearchIsNeverAnsweredWithARetry() async throws {
        let retry = "```hq-replan\n{\"decision\": \"retry\", \"instructions\": \"Try harder.\"}\n```"
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting {
                return desk.sent("t3", .meeting).count == 1 ? retry : ReplanTests.change(ReplanTests.researchFirst)
            }
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 {
                return ReplanTests.beyond("the research never reached me", cause: "inputs")
            }
            return ReplanTests.employee(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(try cards(desk).isEmpty)
        #expect(try topics(desk) == [.plan, .replan])
        #expect(desk.sent("t3", .meeting).map { $0.route?.tier } == [.medium, .large])
        #expect(desk.sent("t3", .meeting).last?.prompt.contains("Trying again isn't an answer here") == true)
        #expect(desk.sent("t3").count == 2, "not once more without the research")
    }

    @Test func aChangeThatDropsSomethingIsTheOwnersAndTheirYesMakesIt() async throws {
        let data = try JSONEncoder().encode(ReplanTests.researchFirst)
        let tasks = String(bytes: data, encoding: .utf8) ?? ""
        let change =
            "```hq-replan\n{\"decision\": \"change\", \"tasks\": \(tasks), \"drops\": [\"the third app\"]}\n```"
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting { return change }
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 {
                return ReplanTests.beyond("no facts to write from", cause: "inputs")
            }
            return ReplanTests.employee(desk, request)
        }
        let (orchestrator, progress) = try await NotesGoal.start(desk)
        #expect(progress == .waiting(["t3": .blocked(.decision)]))
        let card = try #require(try cards(desk).first)
        #expect(card.question.contains("It leaves out: the third app."))
        #expect(try options(card).first == Card.replanAsSuggested && card.recommended == Card.replanAsSuggested)
        #expect(try topics(desk) == [.plan])
        try await orchestrator.answerQuestion(card.id, answer: Card.replanAsSuggested)
        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("not finished"); return }
        #expect(try topics(desk) == [.plan], "the owner's call isn't recorded as the CEO's")
    }

    @Test func aLostCheckCountsAsDropped() throws {
        var old = NotesGoal.plan.tasks[5]
        old.doneWhen = [.file("final.md"), .file("docs/notes.md"), .command("make test")]
        var new = old
        new.doneWhen = [.review("done")]
        let reply = try #require(ReplanBlock.find(in: "```hq-replan\n{\"decision\": \"change\"}\n```"))
        let lost = TaskPipeline.lost(old, [new], reply, goal: "Compare", isRetry: false)
        #expect(lost == ["the file final.md", "the check make test"])
        #expect(TaskPipeline.lost(old, [new], reply, goal: "Save notes.md", isRetry: false).count == 3)
    }

    @Test func aStepUpIsRecordedAndMakesNoCard() async throws {
        let desk = Desk(try World()) { desk, request in
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 {
                return ReplanTests.beyond("the argument won't hold")
            }
            return NotesGoal.done(desk, request)
        }
        let (_, progress) = try await NotesGoal.start(desk, router: true)
        guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
        #expect(try cards(desk).isEmpty)
        #expect(try topics(desk) == [.plan, .modelSize])
        #expect(try desk.world.store.decisions().first?.choice == "Large")
    }

    @Test func theOwnerCanAskToDecideAboutBiggerModels() async throws {
        let desk = Desk(try World()) { desk, request in
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 {
                return ReplanTests.beyond("the argument won't hold")
            }
            return NotesGoal.done(desk, request)
        }
        var rights = DecisionRights()
        rights.ask(.init(topic: .modelSize))
        try desk.world.store.setDecisionRights(rights)
        let (orchestrator, _) = try await NotesGoal.start(desk, router: true)
        let card = try #require(try cards(desk).first)
        #expect(card.kind == Card.sizeKind && desk.sent("t3").count == 1)
        try await orchestrator.answerQuestion(card.id, answer: Card.biggerModel)
        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("not finished"); return }
        #expect(desk.sent("t3").last?.route?.tier == .large)
        #expect(try topics(desk) == [.plan])
    }

    @Test func theWebIsTheOwnersUntilTheyHandItOver() async throws {
        for handed in [false, true] {
            let desk = Desk(try World()) { NotesGoal.done($0, $1) }
            var config = NotesGoal.config(desk.world)
            config.asksAboutWeb = true
            let orchestrator = desk.world.orchestrator(desk, config: config)
            try orchestrator.setWebAlwaysAllowed(handed)
            try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
            let progress = try await orchestrator.advance("g1")
            guard handed else {
                #expect(progress == .waiting([:]))
                #expect(try cards(desk).map(\.kind) == [Card.webKind])
                #expect(desk.sent("t5", .qa).isEmpty)
                continue
            }
            guard case .readyToMerge = progress else { Issue.record("\(progress)"); return }
            #expect(try cards(desk).isEmpty)
            #expect(try topics(desk) == [.plan, .web], "one record for the goal")
            // Reading only: Claude Code's own two tools, and no command of theirs reaches the network.
            let tools = try #require(desk.sent("t5", .qa).first?.limits?.tools)
            #expect(Set(tools).isSuperset(of: ["WebSearch", "WebFetch"]) && !tools.contains("Bash"))
        }
    }

    // MARK: Overturning
}

extension CEODecisionTests {
    /// Someone else gets the task while the owner has it paused, so nothing has started when they overturn it.
    @Test func overturningAReplanPutsThePlanAndTheTaskBack() async throws {
        var other = NotesGoal.plan.tasks[2]
        other.role = "technical-writer"
        let task = other
        let desk = Desk(try World()) { desk, request in
            if request.purpose == .meeting {
                try? desk.world.store.write { db in
                    try db.execute(sql: "UPDATE tasks SET state = 'paused' WHERE id = 't3'")
                }
                return ReplanTests.change([task])
            }
            if request.task == "t3", request.purpose == .work, desk.sent("t3").count == 1 {
                return ReplanTests.beyond("nobody gave me the facts file, it is missing", cause: "inputs")
            }
            return NotesGoal.done(desk, request)
        }
        let (orchestrator, _) = try await NotesGoal.start(desk)
        let store = desk.world.store
        #expect(try desk.world.task("g1", "t3").role == "technical-writer")
        let made = try #require(try store.decisions().first)
        #expect(made.topic == .replan && made.canOverturn)
        try await orchestrator.overturn(try #require(made.id))
        #expect(try desk.world.task("g1", "t3").role == "content-writer")
        let plan = try JSONDecoder().decode(Plan.self, from: Data(try #require(try store.goal("g1")?.planJson).utf8))
        #expect(plan == NotesGoal.plan)
        #expect(try desk.world.task("g1", "t3").taskState == .blocked(.decision))
        let card = try #require(try cards(desk).last)
        #expect(card.state == "pending" && card.recommended == Card.replanAsSuggested)
        await #expect(throws: OrchestratorError.tooLate) { try await orchestrator.overturn(try #require(made.id)) }
        #expect(try store.decisions().first?.overturnedAt != nil)
    }

    @Test func aPlanCanBeTakenBackUntilATaskRuns() async throws {
        var plan = NotesGoal.plan
        plan.tasks[0].instructions = "Search the web for prices and write docs/research.md."
        let webFirst = plan
        let desk = Desk(try World()) { desk, request in
            request.purpose == .plan ? Desk.plan(webFirst) : NotesGoal.done(desk, request)
        }
        var config = NotesGoal.config(desk.world)
        config.asksAboutWeb = true
        let orchestrator = desk.world.orchestrator(desk, config: config)
        try await orchestrator.createGoal(id: "g1", title: "Compare", prompt: "Compare three apps.", kind: .none)
        // The first task waits for the owner's word about the web, so nothing has run.
        _ = try await orchestrator.advance("g1")
        let made = try #require(try desk.world.store.decisions().first)
        #expect(made.topic == .plan && made.canOverturn)
        try await orchestrator.overturn(try #require(made.id))
        #expect(try await orchestrator.advance("g1") == .awaitingPlanApproval)
        #expect(desk.sent.allSatisfy { $0.purpose == .plan })
        try await orchestrator.approvePlan("g1")
        guard case .readyToMerge = try await orchestrator.advance("g1") else { Issue.record("not finished"); return }
        await #expect(throws: OrchestratorError.tooLate) { try await orchestrator.overturn(try #require(made.id)) }
    }

    @Test func aStartedDecisionStays() async throws {
        let answer = Self.route(#"{"route": "answer", "answer": "Two", "rule": "the goal"}"#)
        let desk = try Self.desk(Self.ask("One page or two?", options: ["One", "Two"]), answer)
        let (orchestrator, _) = try await NotesGoal.start(desk)
        for made in try desk.world.store.decisions() {
            await #expect(throws: OrchestratorError.tooLate) { try await orchestrator.overturn(try #require(made.id)) }
        }
        #expect(try cards(desk).isEmpty)
    }

    @Test func theEstimateUsesWhatEarlierTasksTook() async throws {
        let desk = Desk(try World()) { NotesGoal.done($0, $1) }
        #expect(try GoalEstimate.tokens(NotesGoal.plan, desk.world.store) == 7 * GoalEstimate.firstGuess)
        _ = try await NotesGoal.start(desk)
        #expect(try GoalEstimate.tokens(NotesGoal.plan, desk.world.store) != 7 * GoalEstimate.firstGuess)
    }
}
