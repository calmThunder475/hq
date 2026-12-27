import Darwin
import Foundation
import HQModel

/// A run's detailed events, one JSON line each, in a private file (0600) next to the other logs. Only coarse
/// engine events go into SQLite (plan, "Event volume"); this file is what goal replay reads. Every line is
/// redacted before it is written.
enum SessionLog {
    struct Line: Sendable, Codable, Equatable {
        /// Seconds since 1970, on the engine clock.
        var time: Double
        var kind: String
        var payload: String
    }

    static func url(_ paths: HQPaths, goal: String, session: String) -> URL {
        paths.logs.appending(path: "sessions").appending(path: goal).appending(path: "\(session).jsonl")
    }

    /// Appends one line with a single `write` on an `O_APPEND` descriptor, so the executor and the gate can both
    /// append to the same run's log.
    static func append(_ kind: String, payload: String, at time: Date, to url: URL, redactor: Redactor) throws {
        let line = Line(time: time.timeIntervalSince1970, kind: kind, payload: redactor.redact(payload))
        var data = try JSONEncoder().encode(line)
        data.append(UInt8(ascii: "\n"))
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        let descriptor = open(url.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: url.path])
        }
        defer { close(descriptor) }
        let written = data.withUnsafeBytes { write(descriptor, $0.baseAddress, $0.count) }
        guard written == data.count else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
    }

    static func read(_ url: URL) throws -> [Line] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let decoder = JSONDecoder()
        return try Data(contentsOf: url).split(separator: UInt8(ascii: "\n")).compactMap {
            try? decoder.decode(Line.self, from: Data($0))
        }
    }
}
