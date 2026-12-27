import Foundation
import GRDB

/// A row of `employees`: someone who works here now. A permanent employee's id is their role; a temporary copy's is
/// the role and a number (`backend-developer-2`).
public struct EmployeeRecord: Codable, Sendable, Equatable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "employees"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var id: String
    public var role: String
    public var name: String
    public var permanent: Bool
    public var hiredAt: Date

    public init(id: String, role: String, name: String, permanent: Bool, hiredAt: Date) {
        self.id = id
        self.role = role
        self.name = name
        self.permanent = permanent
        self.hiredAt = hiredAt
    }
}
