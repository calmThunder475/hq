import Foundation
import Testing

@testable import HQModel

/// Files under `Packages/HQEngine/`, found from this source file so tests don't depend on the working directory.
enum EngineFiles {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    static func url(_ relative: String) -> URL { root.appending(path: relative) }
    static func data(_ relative: String) throws -> Data { try Data(contentsOf: url(relative)) }
}

struct CorpusCase: Decodable {
    let name: String
    let plan: JSONValue
    let structural: Bool
    let expect: [String]
}

struct Corpus: Decodable {
    let roles: [String]
    let cases: [CorpusCase]
}

@Suite("Plan validation")
struct PlanValidatorTests {
    static let corpus: Corpus = try! JSONDecoder().decode(
        Corpus.self, from: EngineFiles.data("Tests/Fixtures/plans/corpus.json"))
    static let schema: JSONValue = try! JSONDecoder().decode(
        JSONValue.self, from: EngineFiles.data("Schemas/plan.schema.json"))

    var context: PlanContext { PlanContext(hiredRoles: Set(Self.corpus.roles)) }

    @Test("Swift validator reports the expected JSON paths", arguments: corpus.cases.map(\.name))
    func swiftPaths(name: String) throws {
        let item = try #require(Self.corpus.cases.first { $0.name == name })
        let data = try JSONEncoder().encode(item.plan)
        switch PlanValidator.validate(json: data, context: context) {
        case .success:
            #expect(item.expect.isEmpty, "\(name): validated, expected \(item.expect)")
        case .failure(let failure):
            #expect(Set(failure.issues.map(\.path)) == Set(item.expect), "\(name): \(failure.issues)")
        }
    }

    @Test("The schema agrees with Swift on structural cases", arguments: corpus.cases.map(\.name))
    func schemaAgrees(name: String) throws {
        let item = try #require(Self.corpus.cases.first { $0.name == name })
        let schemaPaths = Set(MiniSchema(root: Self.schema).validate(item.plan))
        if item.structural {
            #expect(schemaPaths == Set(item.expect), "\(name): schema said \(schemaPaths.sorted())")
        } else {
            #expect(schemaPaths.isEmpty, "\(name): meaning-only case, but the schema flagged \(schemaPaths.sorted())")
        }
    }

    @Test func publishedExampleValidates() throws {
        let data = try EngineFiles.data("Schemas/plan.example.json")
        let result = PlanValidator.validate(json: data, context: context)
        let plan = try result.get()
        #expect(!plan.needsApproval)
        #expect(MiniSchema(root: Self.schema).validate(try JSONDecoder().decode(JSONValue.self, from: data)).isEmpty)
    }

    @Test func issueRenderingMatchesTheRepairFormat() throws {
        let item = try #require(Self.corpus.cases.first { $0.name == "unknown dependency" })
        let failure = try #require(
            PlanValidator.validate(json: try JSONEncoder().encode(item.plan), context: context).failureValue)
        #expect(
            failure.issues.map(\.description) == [
                #"tasks[2].depends_on[0]: "t9": unknown task; valid ids: t1, t2, t3, t4, t5, t6, t7, t8"#
            ])
        #expect(PlanRepair.reask(failure.issues).contains("- tasks[2].depends_on[0]"))
    }

    @Test func approvalRules() throws {
        var plan = try JSONDecoder().decode(Plan.self, from: EngineFiles.data("Schemas/plan.example.json"))
        #expect(try PlanValidator.validate(plan, context: context).get().needsApproval == false)
        let real = PlanContext(hiredRoles: context.hiredRoles, isRealWorkspace: true)
        #expect(try PlanValidator.validate(plan, context: real).get().needsApproval)
        // The CEO starts big ones too (owner change 13); what they cost is judged when the plan is accepted.
        plan.size = .large
        #expect(try !PlanValidator.validate(plan, context: context).get().needsApproval)
        plan.size = .medium
        var extra = plan.tasks[3]
        extra.id = "t9"
        extra.touches = ["CHANGELOG.md"]
        plan.tasks.append(extra)
        #expect(plan.tasks.count == 9)
        #expect(try !PlanValidator.validate(plan, context: context).get().needsApproval)
    }

    @Test func aDocumentsOnlyRoleCantBeGivenRepoFiles() throws {
        var plan = try JSONDecoder().decode(Plan.self, from: EngineFiles.data("Schemas/plan.example.json"))
        let index = try #require(plan.tasks.firstIndex { $0.phase == .build })
        let role = plan.tasks[index].role
        let docsOnly = PlanContext(hiredRoles: context.hiredRoles, documentsOnlyRoles: [role])
        plan.tasks[index].touches = ["hello.txt"]
        guard case .failure(let issues) = PlanValidator.validate(plan, context: docsOnly) else {
            Issue.record("a docs-only role was given a repo file")
            return
        }
        #expect(issues.issues.contains { $0.rule.contains("writes only documents under docs/") })
        plan.tasks[index].touches = ["docs/notes.md"]
        plan.tasks[index].doneWhen = [.file("docs/notes.md")]
        #expect((try? PlanValidator.validate(plan, context: docsOnly).get()) != nil)
    }

    @Test func overlappingTouchesAreSerialised() throws {
        var plan = try JSONDecoder().decode(Plan.self, from: EngineFiles.data("Schemas/plan.example.json"))
        // t3 and t4 both depend only on t2; disjoint touches run together.
        var validated = try PlanValidator.validate(plan, context: context).get()
        #expect(validated.serialisedAfter["t4"] == nil)
        plan.tasks[3].touches = ["Sources/Export/README.md"]
        validated = try PlanValidator.validate(plan, context: context).get()
        #expect(validated.serialisedAfter["t4"] == ["t3"])
        #expect(Set(validated.predecessors(of: "t4")) == ["t2", "t3"])
        plan.tasks[3].touches = []
        validated = try PlanValidator.validate(plan, context: context).get()
        #expect(validated.serialisedAfter["t4"] == ["t3"], "unknown touches serialise")
    }

    @Test(arguments: [
        (["Sources/A/**"], ["Sources/B/**"], false),
        (["Sources/**"], ["Sources/B/x.swift"], true),
        (["./README.md"], ["README.md"], true),
        (["**/*.swift"], ["Docs/a.md"], true),
        (["docs/a.md"], ["docs/ab.md"], false),
        ([], ["x"], true),
    ])
    func overlapIsConservative(lhs: [String], rhs: [String], overlaps: Bool) {
        #expect(PlanValidator.touchesOverlap(lhs, rhs) == overlaps)
    }
}

@Suite("CEO reply classification")
struct PlanReplyTests {
    @Test func emptyAndRefusal() {
        #expect(PlanReply.classify("  \n") == .empty)
        #expect(PlanReply.classify("I can't help with that.") == .refusal(text: "I can't help with that."))
    }

    @Test func fencedAndBareJSON() {
        let fenced = "Here is the plan:\n```json\n{\"size\": \"S\"}\n```\nThanks."
        #expect(PlanReply.classify(fenced) == .json(Data("{\"size\": \"S\"}".utf8)))
        #expect(PlanReply.classify("plan: {\"a\": 1} done") == .json(Data("{\"a\": 1}".utf8)))
    }

    @Test func malformedGoesToRepair() {
        #expect(PlanReply.classify("{\"size\": S}") == .malformed(text: "{\"size\": S}"))
    }
}

extension Result {
    var failureValue: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}
