import Foundation
import GRDB
import HQModel
import HQTestSupport
import Testing

@testable import HQCompany
@testable import HQStore

@Suite("The company's staff")
struct CompanyTests {
    static let roles = [("backend-developer", "Backend developer"), ("intern", "Intern"), ("ceo", "CEO")]
    let paths: HQPaths
    let clock = TestClock()
    let store: HQStore
    let company: Company

    init() throws {
        paths = try HQPaths.temporary(label: "hq-company")
        store = try HQStore.open(paths: paths, clock: clock)
        company = Company(store: store)
        try company.seed(Self.roles.map { (role: $0.0, name: $0.1) })
    }

    @Test func seedingTwiceChangesNothing() throws {
        try company.rename("intern", to: "  Robin ")
        try company.seed(Self.roles.map { (role: $0.0, name: $0.1) })
        #expect(try company.staff().map(\.name) == ["Backend developer", "CEO", "Robin"])
    }

    @Test func aCopyIsHiredNumberedAndReleased() throws {
        #expect(try company.hire("backend-developer", why: "2 tasks waiting").name == "Backend developer 2")
        #expect(try company.hire("backend-developer", why: "more").id == "backend-developer-3")
        #expect(throws: StaffError.roleFull("backend-developer", limit: 3)) {
            try company.hire("backend-developer", why: "more")
        }
        try company.release("backend-developer-2", why: "nothing left to do")
        #expect(try company.hire("backend-developer", why: "again").id == "backend-developer-2")
        let history = try company.history()
        #expect(history.map(\.kind) == [.hired, .released, .hired, .hired])
        #expect(history.last?.why == "2 tasks waiting")
        #expect(throws: StaffError.unknownRole("astronaut")) { try company.hire("astronaut", why: "") }
    }

    @Test func theCompanyStopsAtSixty() throws {
        try company.seed((0..<56).map { (role: "role-\($0)", name: "Role \($0)") })
        try company.hire("intern", why: "")
        #expect(throws: StaffError.companyFull(limit: 60)) { try company.hire("ceo", why: "") }
    }

    @Test func theDatabaseItselfKeepsOnePermanentEmployeePerRole() throws {
        #expect(throws: StaffError.lastPermanent("Intern")) { try company.release("intern", why: "") }
        for sql in [
            "DELETE FROM employees WHERE id = 'intern'", "DELETE FROM employees",
            "UPDATE employees SET permanent = 0 WHERE id = 'intern'",
            "UPDATE employees SET role = 'ceo' WHERE id = 'intern'",
        ] {
            #expect(throws: StoreError.self, "\(sql)") { try store.write { try $0.execute(sql: sql) } }
        }
        #expect(try company.staff().count == 3)
    }

    @Test("The minimum holds under any sequence of staff actions", arguments: 0..<20)
    func theMinimumHolds(seed: UInt64) throws {
        var random = SplitMix(state: seed)
        for _ in 0..<60 {
            let someone = try #require(try company.staff().randomElement(using: &random))
            switch Int.random(in: 0..<3, using: &random) {
            case 0: _ = try? company.hire(someone.role, why: "")
            case 1: try? company.release(someone.id, why: "")
            default: try company.rename(someone.id, to: "Someone")
            }
            let staff = try company.staff()
            for (role, _) in Self.roles {
                let same = staff.filter { $0.role == role }
                #expect(same.filter(\.permanent).count == 1 && same.count <= Company.maximumPerRole)
            }
        }
    }

    @Test func anOlderStoreKeepsItsTasksUnderTheNewRoles() throws {
        let paths = try HQPaths.temporary(label: "hq-company-old")
        let before = Schema.migrations().prefix { $0.0 != "v9" }
        let old = try HQStore.open(paths: paths, clock: clock, migrations: Array(before))
        let now = clock.now()
        try old.write { db in
            try GoalRecord(id: "g1", title: "Old", prompt: "", workspaceKind: .none, createdAt: now, updatedAt: now)
                .insertIntoOlder(db)
            for (id, role) in [("t1", "product-lead"), ("t2", "designer"), ("t3", "tech-lead")] {
                let task = PlanTask(
                    id: id, role: role, title: id, instructions: "", doneWhen: [.review("x")], phase: .build)
                try TaskRecord(goalId: "g1", task: task, at: now).insertIntoOlder(db)
            }
        }
        try old.pool.close()
        let new = try HQStore.open(paths: paths, clock: clock)
        let tasks = try new.tasks(goal: "g1").sorted { $0.id < $1.id }
        #expect(tasks.map(\.role) == ["product-manager", "ui-ux-designer", "tech-lead"])
        #expect(tasks.map(\.employeeId) == tasks.map(\.role))
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
