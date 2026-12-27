import Foundation
import Testing

@testable import HQModel

@Suite("The staff library")
struct StaffLibraryTests {
    static let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// The owner's table (owner changes, part 0): each department's roles, its lead first where it has one.
    static let company: [Department: [String]] = [
        .leadership: ["ceo", "chief-of-staff"],
        .product: ["product-manager", "business-analyst", "ux-researcher"],
        .design: ["ui-ux-designer", "brand-designer"],
        .engineering: [
            "tech-lead", "frontend-developer", "backend-developer", "mobile-developer", "devops-engineer",
            "security-engineer", "qa-engineer", "technical-writer",
        ],
        .data: ["data-engineer", "data-analyst", "ml-engineer"],
        .business: ["strategy", "market-researcher", "financial-analyst", "operations-manager"],
        .marketingAndSales: [
            "marketing-manager", "content-writer", "seo-specialist", "social-media-manager", "sales-representative",
            "customer-support",
        ],
        .peopleAndAdmin: ["hr-recruiter", "legal-assistant", "executive-assistant", "intern"],
    ]

    func library() -> StaffLibrary {
        StaffLibrary.load(
            roles: Self.repo.appending(path: "Staff/roles"), handbook: Self.repo.appending(path: "Company/handbook.md"))
    }

    @Test func everyCardInTheRepoValidates() {
        let staff = library()
        #expect(staff.problems.isEmpty, "\(staff.problems)")
        #expect(staff.cards.count == 32)
        for (department, roles) in Self.company {
            #expect(Set(staff.cards.values.filter { $0.department == department }.map(\.role)) == Set(roles))
            for role in roles where role != "ceo" {
                #expect(staff.cards[role]?.lead == roles.first, "\(role)")
            }
        }
        #expect(staff.cards["ceo"]?.lead == "chief-of-staff", "the Chief of staff scores the CEO")
    }

    @Test func everyCardHasTheRequiredSectionsAndAModel() {
        for card in library().cards.values {
            for section in RoleCard.requiredSections {
                #expect(card.body.contains("## \(section)"), "\(card.role) lacks \(section)")
            }
            #expect(["opus", "sonnet", "haiku"].contains(card.model), "\(card.role): \(card.model)")
        }
    }

    @Test func leadsAndReviewersGetTheStrongestModelAndTheInternTheFastest() {
        let cards = library().cards
        for role in Self.company.values.compactMap(\.first) + ["chief-of-staff", "security-engineer"] {
            #expect(cards[role]?.model == "opus", "\(role)")
        }
        #expect(cards["intern"]?.model == "haiku")
    }

    @Test func noCardGetsToolsBeyondItsLetters() {
        for card in library().cards.values {
            #expect(card.tools.isSubset(of: card.permittedTools), "\(card.role)")
        }
        let cards = library().cards
        #expect(cards["qa-engineer"]?.tools.contains("Edit") == false, "QA never changes the code")
        #expect(cards["ceo"]?.tools == ["Read", "Grep", "Glob"])
        #expect(cards["market-researcher"]?.tools.contains("WebFetch") == true)
    }

    @Test("Each permission letter gives exactly these tools")
    func lettersToTools() {
        let read: Set = ["Read", "Grep", "Glob"]
        let table: [Permission: Set<String>] = [
            .read: read, .documents: read.union(["Edit", "Write"]), .worktree: read.union(["Edit", "Write"]),
            .toolchain: read.union(["Bash"]), .web: ["WebSearch", "WebFetch"],
        ]
        for letter in Permission.allCases { #expect(letter.tools == table[letter], "\(letter)") }
        for role in CompanyRules.offlineRoles {
            #expect(library().cards[role]?.tools.isDisjoint(with: Permission.web.tools) == true, "\(role)")
        }
    }

    @Test func aSecondEmployeeReviewsWithinTheDepartment() {
        let staff = library()
        #expect(staff.reviewer(of: "backend-developer") == "tech-lead")
        #expect(staff.reviewer(of: "data-analyst") == "tech-lead")
        #expect(staff.reviewer(of: "legal-assistant") == "hr-recruiter")
        #expect(staff.reviewer(of: "content-writer") == "marketing-manager")
        #expect(staff.reviewer(of: "someone-uncarded") == "tech-lead")
        for card in staff.cards.values where !CompanyRules.technical.contains(card.department) {
            let reviewer = staff.reviewer(of: card.role)
            #expect(reviewer != card.role && staff.cards[reviewer]?.department == card.department, "\(card.role)")
        }
    }

    @Test func theSystemPromptIsTheHandbookThenTheCard() throws {
        let prompt = try #require(library().systemPrompt(for: "tech-lead"))
        #expect(prompt.hasPrefix("# HQ handbook"))
        #expect(prompt.contains("# Your role: Tech lead"))
        #expect(library().systemPrompt(for: "nobody") == nil)
    }

    @Test func aBadCardIsLeftOutAndNamed() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-staff-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "no front matter".write(to: folder.appending(path: "broken.md"), atomically: true, encoding: .utf8)
        let good = try String(contentsOf: Self.repo.appending(path: "Staff/roles/intern.md"), encoding: .utf8)
        try good.write(to: folder.appending(path: "misnamed.md"), atomically: true, encoding: .utf8)
        try good.write(to: folder.appending(path: "intern.md"), atomically: true, encoding: .utf8)
        let staff = StaffLibrary.load(roles: folder, handbook: nil)
        #expect(Set(staff.cards.keys) == ["intern"])
        #expect(Set(staff.problems.keys) == ["broken.md", "misnamed.md"])
    }
}
