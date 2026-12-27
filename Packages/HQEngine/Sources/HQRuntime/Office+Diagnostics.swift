import Foundation
import GRDB
import HQModel
import HQStore

/// What a crashed or unreadable run's card shows (plan, M3 "Crash or parse failure").
public struct CrashDetails: Sendable, Equatable {
    public var sessionID: String
    public var logPath: String
    /// The last lines of the session log, redacted, oldest first.
    public var lastLines: [String]
    /// The last lines the CLI wrote to stderr, redacted.
    public var stderrTail: [String]
}

extension Office {
    public static let crashLineCount = 20

    /// The latest session of a task, for its card; nil when it never ran.
    public func crashDetails(goal: String, task: String) throws -> CrashDetails? {
        let session = try store.read { db in
            try SessionRecord.filter(Column("goal_id") == goal && Column("task_id") == task)
                .order(Column("started_at").desc).fetchOne(db)
        }
        guard let session, let path = session.logPath else { return nil }
        let redactor = store.redactor
        let lines = Self.tail(of: URL(filePath: path), count: Self.crashLineCount).map(redactor.redact)
        let stderr = session.cliSessionId.map { setup.paths.logs.appending(path: "\($0).stderr") }
        return CrashDetails(
            sessionID: session.cliSessionId ?? session.id, logPath: Self.tilde(path, home: setup.home),
            lastLines: lines.map { Self.tilde($0, home: setup.home) },
            stderrTail: stderr.map { Self.tail(of: $0, count: Self.crashLineCount).map(redactor.redact) } ?? [])
    }

    /// The bundle **Copy diagnostics** puts on the clipboard: versions, the readiness lines (what `doctor` would
    /// say), the banners, and the last lines of the most recent sessions. Everything is redacted, and the home
    /// folder is written as `~`.
    public func diagnostics(appVersion: String, sessions: Int = 3, linesPerSession: Int = 20) throws -> String {
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        var out = ["# HQ diagnostics", "", "HQ \(appVersion) · macOS \(system)", "", "## Readiness"]
        for check in checks {
            out.append("- \(check.passed ? "ok" : "FAIL") \(check.title): \(check.detail)")
        }
        out += ["", "## Banners"]
        out += banners.isEmpty ? ["- none"] : banners.map { "- \($0.code): \($0.sentence)" }
        let recent = try store.read { db in
            try SessionRecord.order(Column("started_at").desc).limit(sessions).fetchAll(db)
        }
        out += ["", "## Recent sessions"]
        for session in recent {
            out.append("")
            out.append("### \(session.goalId)/\(session.taskId) \(session.purpose) · \(session.state)")
            if let path = session.logPath {
                out += Self.tail(of: URL(filePath: path), count: linesPerSession).map { "    " + $0 }
            }
        }
        let text = store.redactor.redact(out.joined(separator: "\n") + "\n")
        return Self.tilde(text, home: setup.home)
    }

    /// The last `count` lines of a file, reading at most its last 256 KiB.
    static func tail(of url: URL, count: Int) -> [String] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > 262_144 ? size - 262_144 : 0
        try? handle.seek(toOffset: start)
        var data = (try? handle.readToEnd()) ?? Data()
        // A cut part-way into the file starts at the next full line, so it never splits a character.
        if start > 0, let newline = data.firstIndex(of: UInt8(ascii: "\n")) { data = data[(newline + 1)...] }
        let lines = (String(bytes: data, encoding: .utf8) ?? "").split(separator: "\n").map(String.init)
        return Array(lines.suffix(count))
    }

    static func tilde(_ text: String, home: URL) -> String {
        let path = home.standardizedFileURL.path
        guard path.count > 1 else { return text }
        return text.replacingOccurrences(of: path, with: "~")
    }
}
