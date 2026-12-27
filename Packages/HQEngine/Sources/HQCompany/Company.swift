import Foundation
import GRDB
import HQModel
import HQStore

public enum StaffError: Error, Equatable, CustomStringConvertible {
    case lastPermanent(String)
    case roleFull(String, limit: Int)
    case companyFull(limit: Int)
    case unknownRole(String)
    case unknownEmployee(String)
    case emptyName

    public var description: String {
        switch self {
        case .lastPermanent(let name):
            "HQ-STAFF-001: \(name) stays: every role keeps at least one permanent employee"
        case .roleFull(let role, let limit): "HQ-STAFF-002: there are already \(limit) employees with the role \(role)"
        case .companyFull(let limit): "HQ-STAFF-003: the company is full at \(limit) employees"
        case .unknownRole(let role): "HQ-STAFF-004: nobody here has the role \(role)"
        case .unknownEmployee(let id): "HQ-STAFF-005: no employee \(id)"
        case .emptyName: "HQ-STAFF-006: an employee needs a name"
        }
    }
}

/// Who works here. Every role has a permanent employee, always; the rest are temporary copies hired by workload.
/// Idle employees are only rows here: they run nothing and use nothing.
public struct Company: Sendable {
    public static let maximumPerRole = 3
    public static let maximumStaff = 60
    static let hired = "staff.hired", released = "staff.released", renamed = "staff.renamed"

    public let store: HQStore

    public init(store: HQStore) { self.store = store }

    /// Everyone, permanent employees first within each role.
    public func staff() throws -> [EmployeeRecord] {
        try store.read { db in try Self.staff(db) }
    }

    static func staff(_ db: Database) throws -> [EmployeeRecord] {
        try EmployeeRecord.order(Column("role"), Column("permanent").desc, Column("id")).fetchAll(db)
    }

    /// Gives every role its permanent employee. Launching again changes nothing: names the owner chose stay.
    public func seed(_ roles: [(role: String, name: String)]) throws {
        let now = store.now()
        try store.write { db in
            let known = Set(
                try String.fetchAll(db, sql: "SELECT role FROM employees WHERE permanent"))
            for (role, name) in roles where !known.contains(role) {
                try EmployeeRecord(id: role, role: role, name: name, permanent: true, hiredAt: now).insert(db)
            }
        }
    }

    /// A temporary copy: "Backend developer 2", then 3.
    @discardableResult
    public func hire(_ role: String, why: String) throws -> EmployeeRecord {
        let now = store.now()
        let new = try store.write { db -> EmployeeRecord in
            let everyone = try Self.staff(db)
            let same = everyone.filter { $0.role == role }
            guard let first = same.first else { throw StaffError.unknownRole(role) }
            guard same.count < Self.maximumPerRole else {
                throw StaffError.roleFull(role, limit: Self.maximumPerRole)
            }
            guard everyone.count < Self.maximumStaff else { throw StaffError.companyFull(limit: Self.maximumStaff) }
            let taken = Set(same.map(\.id))
            let number = (2...Self.maximumPerRole).first { !taken.contains("\(role)-\($0)") } ?? 2
            let copy = EmployeeRecord(
                id: "\(role)-\(number)", role: role, name: "\(first.name) \(number)", permanent: false, hiredAt: now)
            try copy.insert(db)
            return copy
        }
        try note(Self.hired, new, ["why": .string(why)])
        return new
    }

    public func release(_ id: String, why: String) throws {
        let gone = try store.write { db -> EmployeeRecord in
            guard let employee = try EmployeeRecord.fetchOne(db, key: id) else { throw StaffError.unknownEmployee(id) }
            let others = try EmployeeRecord.filter(
                Column("role") == employee.role && Column("permanent") && Column("id") != id
            ).fetchCount(db)
            guard !employee.permanent || others > 0 else { throw StaffError.lastPermanent(employee.name) }
            try employee.delete(db)
            return employee
        }
        try note(Self.released, gone, ["why": .string(why)])
    }

    public func rename(_ id: String, to name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw StaffError.emptyName }
        let renamed = try store.write { db -> EmployeeRecord in
            guard var employee = try EmployeeRecord.fetchOne(db, key: id) else { throw StaffError.unknownEmployee(id) }
            employee.name = name
            try employee.update(db)
            return employee
        }
        try note(Self.renamed, renamed, [:])
    }

    /// One line of the Staff window's history.
    public struct Change: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable { case hired, released }
        public let id: Int64
        public let kind: Kind
        public let name: String
        public let date: Date
        public let why: String
    }

    /// Hires and releases, newest first.
    public func history(limit: Int = 100) throws -> [Change] {
        let events = try store.read { db in
            try EventRecord.filter([Self.hired, Self.released].contains(Column("kind")))
                .order(Column("seq").desc).limit(limit).fetchAll(db)
        }
        return events.compactMap { event in
            guard let seq = event.seq,
                let fields = try? JSONDecoder().decode([String: String].self, from: Data(event.payload.utf8))
            else { return nil }
            return Change(
                id: seq, kind: event.kind == Self.hired ? .hired : .released, name: fields["name"] ?? "",
                date: event.timestamp, why: fields["why"] ?? "")
        }
    }

    private func note(_ kind: String, _ employee: EmployeeRecord, _ more: [String: JSONValue]) throws {
        let payload = more.merging(["name": .string(employee.name), "role": .string(employee.role)]) { $1 }
        try store.append(
            EventRecord(
                timestamp: store.now(), kind: kind, payload: JSONValue.object(payload).encodedString,
                employeeId: employee.id))
    }
}
