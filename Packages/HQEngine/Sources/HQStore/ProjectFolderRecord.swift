import Foundation
import GRDB
import HQModel

/// A row of `project_folders`: one folder the owner granted, and what HQ knows about it. HQ's own data only.
public struct ProjectFolderRecord: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "project_folders"
    public static let databaseColumnDecodingStrategy = DatabaseColumnDecodingStrategy.convertFromSnakeCase
    public static let databaseColumnEncodingStrategy = DatabaseColumnEncodingStrategy.convertToSnakeCase

    public var project: String
    public var path: String
    public var bookmark: Data?
    public var kind: WorkspaceKind
    public var access: ProjectAccess
    /// How many of its files HQ leaves out of its copy.
    public var leftOut: Int
    public var addedAt: Date
    public var briefJson: String?
    public var briefed: String?
    public var seen: String?
    public var seenAt: Date?

    public init(
        project: String, path: String, bookmark: Data?, kind: WorkspaceKind, access: ProjectAccess, leftOut: Int,
        addedAt: Date
    ) {
        (self.project, self.path, self.bookmark, self.kind) = (project, path, bookmark, kind)
        (self.access, self.leftOut, self.addedAt) = (access, leftOut, addedAt)
    }

    public var brief: ProjectBrief? {
        briefJson.flatMap { try? Self.decoder.decode(ProjectBrief.self, from: Data($0.utf8)) }
    }

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}

extension HQStore {
    public func projectFolders() throws -> [ProjectFolderRecord] {
        try read { db in try ProjectFolderRecord.order(Column("added_at"), Column("rowid")).fetchAll(db) }
    }

    public func projectFolder(_ project: String) throws -> ProjectFolderRecord? {
        try read { db in try ProjectFolderRecord.fetchOne(db, key: project) }
    }

    /// What the owner allows in this folder; nil when they never granted it, or took it back.
    public func projectAccess(_ folder: URL) throws -> ProjectAccess? {
        let path = CanonicalPath.resolve(folder.path)
        return try projectFolders().first { CanonicalPath.resolve($0.path) == path }?.access
    }

    public func changeProjectFolder(_ project: String, _ change: @Sendable (inout ProjectFolderRecord) -> Void) throws {
        try write { db in
            guard var record = try ProjectFolderRecord.fetchOne(db, key: project) else { return }
            change(&record)
            try record.update(db)
        }
    }

    public func keepBrief(_ brief: ProjectBrief, of project: String, at fingerprint: String?) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let json = String(bytes: try encoder.encode(brief), encoding: .utf8)
        try changeProjectFolder(project) {
            $0.briefJson = json
            $0.briefed = fingerprint
        }
    }
}
