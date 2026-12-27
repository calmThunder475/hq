import Foundation
import GRDB
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// What the Staff window shows.
public struct StaffPage: Sendable, Equatable {
    public struct Person: Sendable, Equatable, Identifiable {
        public let id: String
        public let role: String
        public let name: String
        public let roleName: String
        public let permanent: Bool
        /// "Claude Code · opus", or "Codex".
        public let brain: String
        public let status: Status
        /// The task they are on.
        public let task: String?
        /// Set when the role's card doesn't validate, so nobody can work with it.
        public let cardProblem: String?
        /// The drill scores, oldest first; a temporary copy has none.
        public var scores: [Double] = []
        /// The brain the owner chose for the role, and why it can't be another one.
        public var works = Brain.claudeCode
        public var brainLock: String?
        public var level: Level { Level(scores) }
    }

    public enum Status: Sendable, Equatable { case working, waiting, stuck, paused, asleep, free }

    public struct Group: Sendable, Equatable, Identifiable {
        public let department: Department
        public let people: [Person]
        public var id: String { department.rawValue }
    }

    /// One role that waits or works, for the chart.
    public struct Load: Sendable, Equatable, Identifiable {
        public let department: Department
        public let time: Date
        public let ready: Int
        public let working: Int
        public var id: String { "\(department.rawValue)-\(time.timeIntervalSince1970)" }
    }

    /// An "Always for this employee" the owner gave. It belongs to the role, so its copies have it too.
    public struct Grant: Sendable, Equatable, Identifiable {
        public let id: Int64
        public let role: String
        /// "Bash: npm run lint".
        public let text: String
        public let since: Date
    }

    public var groups: [Group] = []
    public var grants: [Grant] = []
    public var load: [Load] = []
    /// Whether anything worked or waited in the last seven days, for the empty chart's words.
    public var workedThisWeek = false
    public var history: [Company.Change] = []
    public var projects: [Project] = []
    /// The brains a role or a goal can be given.
    public var brains: [Brain] = [.claudeCode]

    public init() {}

    public var headcount: Int { groups.map(\.people.count).reduce(0, +) }
    public var temporary: Int { groups.flatMap(\.people).filter { !$0.permanent }.count }

    /// "32 permanent · 2 temporary".
    public var headline: String { "\(headcount - temporary) permanent · \(temporary) temporary" }

    /// Why nobody more can be hired for a role; nil when someone can.
    public func whyNoHire(_ role: String) -> String? {
        let same = groups.flatMap(\.people).filter { $0.role == role }.count
        if same >= Company.maximumPerRole { return "There are already \(Company.maximumPerRole) of this role." }
        return headcount >= Company.maximumStaff ? "The company is full at \(Company.maximumStaff)." : nil
    }
}

extension Department {
    public var title: String {
        switch self {
        case .leadership: "Leadership"
        case .product: "Product"
        case .design: "Design"
        case .engineering: "Engineering"
        case .data: "Data"
        case .business: "Business"
        case .marketingAndSales: "Marketing & sales"
        case .peopleAndAdmin: "People & admin"
        }
    }
}

extension Office {
    public func staffPage() throws -> StaffPage {
        var page = StaffPage()
        let library = staff
        let tasks = try store.read { db in try TaskRecord.fetchAll(db) }
            .filter { !($0.taskState?.isFinished ?? true) && $0.taskState != .planned }
        let scores = try book.scores().mapValues { $0.map(\.score) }
        let live = Set((orchestrator.pulses + demo.pulses).map(\.employee))
        let chosen = brains.settings.roles, main = brains.main
        page.brains = brains.choices
        let people = try company.staff().map { record -> StaffPage.Person in
            let mine = tasks.filter { $0.who == record.id }.max { $0.updatedAt < $1.updatedAt }
            let card = library.cards[record.role]
            let lock = library.brainLock(record.role, main: main)
            let brain = lock == nil ? chosen[record.role] ?? main : main
            var person = StaffPage.Person(
                id: record.id, role: record.role, name: record.name, roleName: card?.name ?? record.role,
                permanent: record.permanent,
                brain: card.map { brain == .claudeCode ? "\(brain.title) · \($0.model)" : brain.title } ?? "",
                status: live.contains(record.id) ? .working : Self.status(mine?.taskState), task: mine?.title,
                cardProblem: library.problems["\(record.role).md"], scores: scores[record.id] ?? [])
            (person.works, person.brainLock) = (brain, lock)
            return person
        }
        let departments = library.cards.mapValues(\.department)
        // A role whose card is broken stays where its bundled card would be: with whoever leads nothing, at the end.
        let grouped = Dictionary(grouping: people) { departments[$0.role] ?? .peopleAndAdmin }
        page.groups = Department.allCases.compactMap { department in
            grouped[department].map { StaffPage.Group(department: department, people: Self.order($0, library)) }
        }
        page.load = try load(departments)
        page.workedThisWeek = try !page.load.isEmpty || !company.workload(hours: 7 * 24).isEmpty
        page.grants = try grants()
        page.history = try company.history()
        page.projects = try projects.all()
        return page
    }

    private func grants() throws -> [StaffPage.Grant] {
        try store.read { db in
            try GrantRecord.filter(Column("kind") == "persistent" && Column("revoked_at") == nil)
                .order(Column("created_at")).fetchAll(db)
        }.compactMap { grant in
            guard let id = grant.id, let role = grant.employeeId else { return nil }
            return StaffPage.Grant(id: id, role: role, text: "\(grant.tool): \(grant.match)", since: grant.createdAt)
        }
    }

    /// The lead first, then by role; permanent before temporary.
    private static func order(_ people: [StaffPage.Person], _ library: StaffLibrary) -> [StaffPage.Person] {
        let leads = Set(library.cards.values.map(\.lead))
        func key(_ person: StaffPage.Person) -> [String] {
            [leads.contains(person.role) ? "0" : "1", person.roleName, person.permanent ? "" : person.id]
        }
        return people.sorted { key($0).lexicographicallyPrecedes(key($1)) }
    }

    private static func status(_ state: TaskState?) -> StaffPage.Status {
        switch state {
        case .working, .inReview: .working
        case .blocked(.approval), .blocked(.question), .blocked(.decision), .blocked(.plan): .waiting
        case .blocked(.hooks), .blocked(.git): .stuck
        case .blocked(.budget), .paused: .paused
        case .asleep: .asleep
        case .planned, .done, .failed, nil: .free
        }
    }

    private func load(_ departments: [String: Department]) throws -> [StaffPage.Load] {
        let samples = try company.workload()
        return Dictionary(grouping: samples, by: \.timestamp).sorted { $0.key < $1.key }.flatMap { time, all in
            Dictionary(grouping: all) { departments[$0.role] ?? .peopleAndAdmin }
                .sorted { $0.key.rawValue < $1.key.rawValue }.map { department, rows in
                    StaffPage.Load(
                        department: department, time: time, ready: rows.map(\.ready).reduce(0, +),
                        working: rows.map(\.working).reduce(0, +))
                }
        }
    }
}
