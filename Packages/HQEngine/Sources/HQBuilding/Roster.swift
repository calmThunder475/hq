import Foundation

/// How an employee is drawn. Only a look: it never reaches a prompt, a permission, the router or an event.
public enum Look: String, Codable, Sendable, CaseIterable { case human, toolbot }

public enum Department: String, Codable, Sendable, CaseIterable {
    case leadership, product, design, engineering, data, business, marketing, people

    public var title: String {
        switch self {
        case .leadership: "Leadership"
        case .product: "Product"
        case .design: "Design"
        case .engineering: "Engineering"
        case .data: "Data"
        case .business: "Business"
        case .marketing: "Marketing & sales"
        case .people: "People & admin"
        }
    }
}

/// What a person looks like: numbers into the office's colour tables.
public struct Person: Hashable, Codable, Sendable {
    public enum Cut: String, Codable, Sendable, CaseIterable { case short, quiff, bob, long, bun, curly }
    public enum Outfit: String, Codable, Sendable, CaseIterable { case shirt, knit, jacket, tee }
    public var skin: Int
    public var hair: Int
    public var cut: Cut
    public var outfit: Outfit

    public init(skin: Int, hair: Int, cut: Cut, outfit: Outfit) {
        (self.skin, self.hair, self.cut, self.outfit) = (skin, hair, cut, outfit)
    }
}

/// The 32 roles the office can draw: department, default look, and the human look. The same table as `team.py`.
public struct RoleLook: Sendable {
    public let role: String
    public let label: String
    public let department: Department
    public let look: Look
    public let person: Person
}

public enum Roster {
    /// Role cards write `tech-lead`; the models are called `tech_lead`.
    public static func key(_ role: String) -> String { role.replacingOccurrences(of: "-", with: "_") }

    public static subscript(role: String) -> RoleLook? { byRole[key(role)] }

    public static let all: [RoleLook] = [
        make("ceo", "CEO", .leadership, .human, Head(2, 5, .short)),
        make("chief_of_staff", "Chief of staff", .leadership, .human, Head(0, 1, .bun)),
        make("product_manager", "Product manager", .product, .human, Head(1, 0, .bob)),
        make("business_analyst", "Business analyst", .product, .toolbot, Head(4, 2, .quiff)),
        make("ux_researcher", "UX researcher", .product, .human, Head(3, 3, .curly)),
        make("ui_ux_designer", "UI/UX designer", .design, .human, Head(4, 0, .long)),
        make("brand_designer", "Brand designer", .design, .human, Head(1, 3, .curly)),
        make("tech_lead", "Tech lead", .engineering, .human, Head(0, 2, .quiff)),
        make("frontend_developer", "Frontend developer", .engineering, .toolbot, Head(2, 3, .bun)),
        make("backend_developer", "Backend developer", .engineering, .toolbot, Head(4, 1, .short)),
        make("mobile_developer", "Mobile developer", .engineering, .toolbot, Head(0, 4, .bob)),
        make("devops_engineer", "DevOps engineer", .engineering, .toolbot, Head(3, 3, .short)),
        make("security_engineer", "Security engineer", .engineering, .toolbot, Head(1, 5, .bob)),
        make("qa_engineer", "QA engineer", .engineering, .toolbot, Head(4, 0, .curly)),
        make("technical_writer", "Technical writer", .engineering, .toolbot, Head(2, 3, .long)),
        make("data_analyst", "Data analyst", .data, .toolbot, Head(0, 5, .short)),
        make("data_engineer", "Data engineer", .data, .toolbot, Head(1, 0, .quiff)),
        make("ml_engineer", "ML engineer", .data, .toolbot, Head(3, 3, .bun)),
        make("market_researcher", "Market researcher", .business, .toolbot, Head(4, 4, .long)),
        make("financial_analyst", "Financial analyst", .business, .toolbot, Head(2, 3, .short)),
        make("operations_manager", "Operations manager", .business, .toolbot, Head(0, 1, .curly)),
        make("strategy", "Strategy", .business, .human, Head(3, 3, .bob)),
        make("marketing_manager", "Marketing manager", .marketing, .human, Head(0, 4, .quiff)),
        make("content_writer", "Content writer", .marketing, .toolbot, Head(1, 0, .bun)),
        make("seo_specialist", "SEO specialist", .marketing, .toolbot, Head(4, 2, .short)),
        make("social_media_manager", "Social media manager", .marketing, .toolbot, Head(2, 3, .curly)),
        make("sales_representative", "Sales representative", .marketing, .human, Head(4, 1, .short)),
        make("customer_support", "Customer support", .marketing, .human, Head(1, 2, .long)),
        make("hr_recruiter", "HR / recruiter", .people, .human, Head(3, 3, .bun)),
        make("legal_assistant", "Legal assistant", .people, .human, Head(0, 5, .bob)),
        make("executive_assistant", "Executive assistant", .people, .human, Head(1, 1, .quiff)),
        make("intern", "Intern", .people, .toolbot, Head(4, 4, .curly)),
    ]

    static let byRole = Dictionary(uniqueKeysWithValues: all.map { ($0.role, $0) })

    private struct Head {
        let skin: Int, hair: Int, cut: Person.Cut
        init(_ skin: Int, _ hair: Int, _ cut: Person.Cut) {
            self.skin = skin
            self.hair = hair
            self.cut = cut
        }
    }

    private static func make(
        _ role: String, _ label: String, _ department: Department, _ look: Look, _ head: Head
    ) -> RoleLook {
        let outfit = Person.Outfit.allCases[(head.skin + head.hair * 2 + role.count) % 4]
        return RoleLook(
            role: role, label: label, department: department, look: look,
            person: Person(skin: head.skin, hair: head.hair, cut: head.cut, outfit: outfit))
    }
}
