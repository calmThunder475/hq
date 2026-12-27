import Foundation

/// One exercise from `Staff/drills/<role>/<id>.md`: a task, something to work on, and what a good answer has. The
/// trainee never sees the rubric.
public struct Drill: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var task: String
    public var fixture: String
    public var rubric: String

    public init(id: String, title: String, task: String, fixture: String, rubric: String) {
        self.id = id
        self.title = title
        self.task = task
        self.fixture = fixture
        self.rubric = rubric
    }

    /// Nil when a part is missing or empty.
    public init?(id: String, markdown: String) {
        var title = ""
        var parts: [String: [Substring]] = [:]
        var part: String?
        for line in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("# "), part == nil {
                title = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            } else if ["## Task", "## Fixture", "## Rubric"].contains(line) {
                part = String(line.dropFirst(3))
            } else if let part {
                parts[part, default: []].append(line)
            }
        }
        func text(_ name: String) -> String {
            (parts[name] ?? []).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        self.init(id: id, title: title, task: text("Task"), fixture: text("Fixture"), rubric: text("Rubric"))
        guard isComplete else { return nil }
    }

    public var isComplete: Bool { ![title, task, fixture, rubric].contains(where: \.isEmpty) }

    public var markdown: String {
        "# \(title)\n\n## Task\n\n\(task)\n\n## Fixture\n\n\(fixture)\n\n## Rubric\n\n\(rubric)\n"
    }

    /// What the trainee gets.
    public var exercise: String { "# \(title)\n\n\(task)\n\n---\n\n\(fixture)\n" }

    /// Every valid drill in a role's folder, by file name.
    public static func all(in folder: URL) -> [Drill] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { file in
                (try? String(contentsOf: file, encoding: .utf8)).flatMap {
                    Drill(id: file.deletingPathExtension().lastPathComponent, markdown: $0)
                }
            }
    }
}

/// `Staff/drills/sources.yml`: which roles use a tool, and the official sites its news may be read from.
public struct TrainingSources: Sendable, Equatable {
    public var roles: [String: Set<String>] = [:]
    public var domains: [String: [String]] = [:]

    public init() {}

    /// Lines like `swift.roles: [mobile-developer]` and `swift.domains: [swift.org]`.
    public init(_ text: String) {
        guard case .success(let values) = FrontMatter.parse(text) else { return }
        for (key, value) in values {
            guard let dot = key.lastIndex(of: "."), let list = value.list else { continue }
            let tool = String(key[..<dot])
            switch key[key.index(after: dot)...] {
            case "roles": roles[tool] = Set(list)
            case "domains": domains[tool] = list
            default: break
            }
        }
    }

    public func tools(for role: String) -> [String] { roles.filter { $0.value.contains(role) }.keys.sorted() }

    public func domains(for role: String) -> [String] {
        Array(Set(tools(for: role).flatMap { domains[$0] ?? [] })).sorted()
    }
}
