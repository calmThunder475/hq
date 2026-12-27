import Foundation
import Testing

@testable import HQModel

@Suite("Company rules")
struct CompanyRulesTests {
    @Test func aLegalOrFinancialDocumentStartsAsADraft() {
        let line = CompanyRules.draftLine("lawyer")
        #expect(line == "Draft. Check with a qualified lawyer before using it.")
        for good in [line, "# \(line)\n\nTerms", "> **\(line)**", "<html><head><title>x</title></head><p>\(line)</p>"] {
            #expect(CompanyRules.startsAsDraft(good, role: "legal-assistant"), "\(good)")
        }
        for bad in ["", "# Terms\n\n\(line)", "Draft.", CompanyRules.draftLine("accountant")] {
            #expect(!CompanyRules.startsAsDraft(bad, role: "legal-assistant"), "\(bad)")
        }
        #expect(CompanyRules.startsAsDraft(CompanyRules.draftLine("accountant"), role: "financial-analyst"))
        #expect(CompanyRules.startsAsDraft("Anything", role: "content-writer"))
    }

    @Test func contactDetailsAreFound() {
        let text = """
            Write to jo@acme.io or JO@acme.io, or call +44 20 7946 0958, (020) 7946 0123, 415-867-5309.
            Not these: you@example.com, 2026-12-24, 1,250,000, 10.0.0.1, version 1.2.3, 555-010-1234? $415.00
            """
        let found = CompanyRules.contacts(in: text)
        #expect(found.filter { $0.contains("@") } == ["jo@acme.io"])
        #expect(found.contains("+44 20 7946 0958") && found.contains("415-867-5309"))
        #expect(found.contains("(020) 7946 0123"))
        #expect(CompanyRules.contacts(in: "On 2026-12-24 we sold 1,250,000 at 10.0.0.1 for $415.00").isEmpty)
    }

    @Test func onlyContactsTheOwnerDidNotSupplyAreFlagged() {
        let text = "Mail jo@acme.io or sam@rival.io, call 415-867-5309."
        #expect(
            CompanyRules.unknownContacts(in: text, supplied: "Use Jo@Acme.io and (415) 867 5309")
                == ["sam@rival.io"])
    }

    static func plan(reviewer: String, builder: String = "content-writer", sensitive: Bool = false) -> Plan {
        func task(_ id: String, _ role: String, _ phase: Phase, _ needs: [String]) -> PlanTask {
            PlanTask(
                id: id, role: role, title: id, instructions: "Do it", dependsOn: needs, doneWhen: [.review("done")],
                phase: phase)
        }
        return Plan(
            size: .small, ui: false,
            tasks: [
                task("t1", builder, .build, []), task("t2", reviewer, .review, ["t1"]),
                task("t3", "qa-engineer", .test, ["t2"]),
            ], touchesSensitive: sensitive)
    }

    func problems(_ plan: Plan) -> [ValidationIssue] {
        let cards = StaffLibraryTests().library().cards
        let context = PlanContext(hiredRoles: Set(cards.keys), departments: cards.mapValues(\.department))
        if case .failure(let found) = PlanValidator.validate(plan, context: context) { return found.issues }
        return []
    }

    @Test func workThatIsNotTechnicalIsReviewedInItsDepartment() throws {
        #expect(problems(Self.plan(reviewer: "marketing-manager")).isEmpty)
        let outside = try #require(problems(Self.plan(reviewer: "tech-lead")).first)
        #expect(outside.path == "tasks[1].role")
        #expect(outside.example.contains("marketing-manager") && !outside.example.contains("content-writer"))
        #expect(!problems(Self.plan(reviewer: "content-writer")).isEmpty, "nobody reviews their own work")
        #expect(problems(Self.plan(reviewer: "tech-lead", builder: "backend-developer")).isEmpty)
    }

    @Test func aSensitiveGoalNeedsTheSecurityEngineerInTest() throws {
        var plan = Self.plan(reviewer: "marketing-manager", sensitive: true)
        #expect(problems(plan).map(\.path) == ["tasks"])
        plan.tasks[2].role = "security-engineer"
        #expect(problems(plan).isEmpty)
        let saved = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
        #expect(saved == plan)
        let old = Data(#"{"size": "S", "ui": false, "tasks": []}"#.utf8)
        #expect(try !JSONDecoder().decode(Plan.self, from: old).touchesSensitive, "plans saved before the flag")
        let wrong = Data(#"{"size": "S", "ui": false, "touches_sensitive": "yes", "tasks": []}"#.utf8)
        guard case .failure(let found) = PlanValidator.validate(json: wrong, context: PlanContext(hiredRoles: []))
        else { return #expect(Bool(false), "a flag that isn't true or false") }
        #expect(found.issues.map(\.path).contains("touches_sensitive"))
    }
}
