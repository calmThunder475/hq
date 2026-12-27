import Foundation
import HQCompany
import HQModel
import HQStore
import Testing

@testable import HQOrchestrator
@testable import HQRuntime

@Suite("The owner's copies of the role cards")
struct StaffCardTests {
    @Test func aCardTheOwnerNeverEditedTakesACorrection() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "hq-card-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let card = repo.appending(path: "Staff/roles/intern.md"), target = root.appending(path: "intern.md")
        let now = try String(contentsOf: card, encoding: .utf8)
        // The M4 card, as an older HQ copied it.
        let old = now.replacingOccurrences(of: "department: people-and-admin", with: "department: engineering")
            .replacingOccurrences(of: "permissions: [D, W]", with: "permissions: [R, D]")
            .replacingOccurrences(of: "lead: hr-recruiter", with: "lead: tech-lead")
        try old.write(to: target, atomically: true, encoding: .utf8)
        try Office.installCard(card, at: target)
        #expect(try String(contentsOf: target, encoding: .utf8) == now)
        try (old + "\nMine.").write(to: target, atomically: true, encoding: .utf8)
        try Office.installCard(card, at: target)
        #expect(try String(contentsOf: target, encoding: .utf8).hasSuffix("Mine."), "an edited card is kept")
    }

    @Test func anEditedCardWorksAtOnceAndTheEarlierOneIsKept() async throws {
        let rig = try OfficeRig(staff: EvalTests.repo)
        let office = rig.office
        let before = try office.cardText("intern")
        let after = before.replacingOccurrences(of: "model: haiku", with: "model: sonnet")
        try await office.saveCard("intern", after)
        #expect(office.staff.cards["intern"]?.model == "sonnet")
        #expect(await office.orchestrator.config.staff.cards["intern"]?.model == "sonnet", "the next run uses it")
        let earlier = office.cardFile("intern").deletingLastPathComponent().appending(path: "earlier")
        let kept = try FileManager.default.contentsOfDirectory(at: earlier, includingPropertiesForKeys: nil)
        #expect(try kept.map { try String(contentsOf: $0, encoding: .utf8) } == [before])

        let broken = after.replacingOccurrences(of: "department: people-and-admin", with: "department: space")
        await #expect(throws: CardProblem.self) { try await office.saveCard("intern", broken) }
        await #expect(throws: CardProblem.self) {
            try await office.saveCard("intern", after.replacingOccurrences(of: "role: intern", with: "role: ceo"))
        }
        #expect(try office.cardText("intern") == after, "a card with a mistake is never saved")
        try await office.saveHandbook("# HQ handbook\n\nBe kind.")
        #expect(office.staff.systemPrompt(for: "intern")?.contains("Be kind.") == true)
        await rig.tearDown()
    }

    @Test func theStaffWindowListsEveryoneByDepartment() async throws {
        let rig = try OfficeRig(staff: EvalTests.repo)
        try await rig.office.hire("backend-developer")
        try rig.office.company.note(
            WorkQueue(
                waiting: ["backend-developer", "tech-lead"].map {
                    .init(goal: "g", task: $0, role: $0, project: "p", since: .distantPast, onlyForSlot: false)
                }))
        let page = try await rig.office.staffPage()
        #expect(page.headline == "32 permanent · 1 temporary")
        #expect(page.groups.map(\.department) == Department.allCases)
        let engineering = try #require(page.groups.first { $0.department == .engineering })
        #expect(engineering.people.map(\.name).prefix(3) == ["Tech lead", "Backend developer", "Backend developer 2"])
        #expect(engineering.people.first?.brain == "Claude Code · opus")
        #expect(engineering.people.allSatisfy { $0.status == .free })
        #expect(page.load.map(\.ready) == [2] && page.load.first?.department == .engineering)
        #expect(page.whyNoHire("backend-developer") == nil)
        try await rig.office.hire("backend-developer")
        #expect(try await rig.office.staffPage().whyNoHire("backend-developer") == "There are already 3 of this role.")
        await rig.tearDown()
    }

    @Test func anAlwaysIsListedAndCanBeTakenBack() async throws {
        let rig = try OfficeRig(staff: EvalTests.repo)
        let office = rig.office
        let now = office.store.now()
        try office.store.write { db in
            var always = GrantRecord(
                kind: "persistent", sessionId: nil, tool: "Bash", match: "npm run lint", approvalId: nil,
                createdAt: now, expiresAt: nil)
            always.employeeId = "backend-developer"
            try always.insert(db)
            var once = GrantRecord(
                kind: "single", sessionId: nil, tool: "Bash", match: "x", approvalId: nil, createdAt: now,
                expiresAt: nil)
            try once.insert(db)
        }
        let grants = try await office.staffPage().grants
        #expect(grants.map(\.text) == ["Bash: npm run lint"] && grants.first?.role == "backend-developer")
        try await office.revoke(grant: try #require(grants.first?.id))
        #expect(try await office.staffPage().grants.isEmpty)
        await rig.tearDown()
    }
}
