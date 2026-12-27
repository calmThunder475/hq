import GRDB
import HQStore

extension PersistableRecord {
    /// Inserts the row into a database from an older HQ: only the columns it had then.
    public func insertIntoOlder(_ db: Database) throws {
        let known = Set(try db.columns(in: Self.databaseTableName).map(\.name))
        let row = try databaseDictionary.filter { known.contains($0.key) }.sorted { $0.key < $1.key }
        try db.execute(
            sql: """
                INSERT INTO \(Self.databaseTableName) (\(row.map(\.key).joined(separator: ", ")))
                VALUES (\(row.map { _ in "?" }.joined(separator: ", ")))
                """, arguments: StatementArguments(row.map(\.value)))
    }
}
