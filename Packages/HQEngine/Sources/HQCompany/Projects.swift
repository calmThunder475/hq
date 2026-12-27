import Foundation
import GRDB
import HQModel
import HQStore

/// What goals are grouped by. The owner sets each one's priority, which decides its share of the working slots.
public struct Project: Sendable, Equatable, Identifiable {
    /// Goals given without a project.
    public static let general = "default"

    public let name: String
    public var priority: ProjectPriority

    public var id: String { name }
    public var title: String { name == Self.general ? "General" : name }

    public init(name: String, priority: ProjectPriority = .normal) {
        self.name = name
        self.priority = priority
    }
}

public struct Projects: Sendable {
    public let store: HQStore

    public init(store: HQStore) { self.store = store }

    /// Every project, General first.
    public func all() throws -> [Project] {
        try store.read { db in
            var known: [String: ProjectPriority] = [Project.general: .normal]
            for name in try String.fetchAll(db, sql: "SELECT DISTINCT project FROM goals") { known[name] = .normal }
            for row in try Row.fetchAll(db, sql: "SELECT name, priority FROM projects") {
                let priority: String = row["priority"]
                known[row["name"]] = ProjectPriority(rawValue: priority) ?? .normal
            }
            return known.map { Project(name: $0.key, priority: $0.value) }.sorted {
                ($0.name == Project.general ? 0 : 1, $0.name.lowercased(), $0.name)
                    < ($1.name == Project.general ? 0 : 1, $1.name.lowercased(), $1.name)
            }
        }
    }

    public func priorities() throws -> [String: ProjectPriority] {
        Dictionary(try all().map { ($0.name, $0.priority) }) { first, _ in first }
    }

    /// Adds a project or changes its priority. The name is trimmed; an empty one is General.
    @discardableResult
    public func set(_ name: String, priority: ProjectPriority) throws -> Project {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty || trimmed == "General" ? Project.general : trimmed
        let now = store.now()
        try store.write { db in
            try db.execute(
                sql: """
                    INSERT INTO projects (name, priority, created_at) VALUES (?, ?, ?)
                    ON CONFLICT(name) DO UPDATE SET priority = excluded.priority
                    """, arguments: [name, priority.rawValue, now])
        }
        return Project(name: name, priority: priority)
    }
}
