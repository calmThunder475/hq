import CryptoKit
import Foundation
import Synchronization

/// Lessons kept between tasks (brief: Memory): each role's own notes and each workspace's notes, in HQ's data
/// folder, never in the owner's project. Entries are redacted before they're written and the files stay short.
public struct MemoryNotes: Sendable {
    public let dataRoot: URL
    /// Entries kept per file; older ones drop off the top.
    public static let keep = 60
    /// Entries put in a run's prompt, newest last.
    public static let shown = 25
    /// The longest entry kept, in characters.
    public static let entryLimit = 300

    public init(dataRoot: URL) { self.dataRoot = dataRoot }

    /// `Staff/<role>.notes.md`, next to the role cards.
    public func role(_ role: String) -> URL {
        dataRoot.appending(path: "Staff/\(Self.safe(role)).notes.md")
    }

    /// `Workspaces/<hash>.notes.md`, keyed by the workspace's path (or the project, for HQ's own work repos).
    public func workspace(_ key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return dataRoot.appending(path: "Workspaces/\(digest).notes.md")
    }

    /// The owner's calls on decision cards, beside the handbook.
    public var precedents: URL { dataRoot.appending(path: "Company/precedents.md") }

    static func safe(_ name: String) -> String {
        let kept = name.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        return kept.isEmpty ? "unknown" : kept
    }

    /// The file's entries, oldest first.
    public func entries(_ file: URL) -> [String] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { String($0.dropFirst(2)) }
    }

    /// Two runs of one role may end at once; each file is read and written by one of them at a time.
    private static let turn = Mutex(())

    /// Appends new lessons, redacted, trimmed and without repeats, keeping the newest `keep`.
    public func append(_ lessons: [String], to file: URL, title: String, redactor: Redactor) throws {
        try Self.turn.withLock { _ in
            try write(entries(file) + lessons.map { Self.clean($0, redactor) }, to: file, title: title)
        }
    }

    /// Puts `new` where `old` was: lessons someone added in the meantime stay, after it.
    public func replace(_ old: [String], with new: [String], in file: URL, title: String, redactor: Redactor) throws {
        try Self.turn.withLock { _ in
            let added = entries(file).filter { !old.contains($0) }
            try write(new.map { Self.clean($0, redactor) } + added, to: file, title: title)
        }
    }

    private static func clean(_ lesson: String, _ redactor: Redactor) -> String {
        let line = redactor.redact(lesson).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(
            in: .whitespaces)
        return line.count > entryLimit ? String(line.prefix(entryLimit)) + "…" : line
    }

    private func write(_ lines: [String], to file: URL, title: String) throws {
        var entries: [String] = []
        for line in lines where !line.isEmpty && !entries.contains(line) { entries.append(line) }
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let body = "# \(title)\n\n" + entries.suffix(Self.keep).map { "- \($0)\n" }.joined()
        try body.write(to: file, atomically: true, encoding: .utf8)
    }

    /// The newest entries as a prompt section, or nil when there are none.
    public func section(_ heading: String, _ file: URL) -> String? {
        let recent = entries(file).suffix(Self.shown)
        guard !recent.isEmpty else { return nil }
        return "## \(heading)\n\n" + recent.map { "- \($0)" }.joined(separator: "\n")
    }
}
