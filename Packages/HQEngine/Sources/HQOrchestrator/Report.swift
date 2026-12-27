import Foundation
import HQGit
import HQModel

/// What the owner reads when a goal is ready to merge (plan, M2 "Report").
public struct Report: Sendable, Equatable, Codable {
    public struct TaskLine: Sendable, Equatable, Codable {
        public var id: String
        public var title: String
        public var role: String
        public var phase: Phase
        public var state: String
        public var attempts: Int
        public var reviewRounds: Int
        /// Files the task changed that it didn't declare in `touches[]`.
        public var undeclared: [String]
    }

    public struct Usage: Sendable, Equatable, Codable {
        public var toolCalls: Int
        public var tokens: Int
        /// A run's safety hooks failed, so some of its tool calls may be missing.
        public var isIncomplete: Bool?
    }

    public var goal: String
    public var title: String
    public var size: GoalSize
    public var workspace: WorkspaceKind
    public var branch: String
    public var tasks: [TaskLine]
    public var files: [FileStat]
    public var usage: Usage
    /// What's left for the owner: unchecked commands, undeclared files, the Merge itself.
    public var left: [String]
    public var generatedAt: Date
    /// Steps that used a role card's written checklist because their gstack skill wasn't installed.
    public var fallbacks: [String] = []
    /// The goal's decision meetings: each transcript's path in HQ's data folder.
    public var meetings: [String] = []
    /// Documents in the goal's `docs/` scratch folder (research, drafts), relative to it.
    public var documents: [String] = []
    /// Usage by model size and the estimated saving, when the router picked the models.
    public var routing: UsageSplit?
    /// Which work ran on Large and why, and how often the CEO planned (trial finding 23).
    public var large: [LargeWork] = []
    public var planningRuns = 0
    /// CEO runs that only asked the owner something they had already answered (trial finding 28d).
    public var repeats = RepeatedRuns()
}

extension Report {
    enum CodingKeys: String, CodingKey {
        case goal, title, size, workspace, branch, tasks, files, usage, left, generatedAt, fallbacks, meetings,
            documents, routing, large, planningRuns, repeats
    }

    /// Reports saved before M4 have no `fallbacks`.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        goal = try values.decode(String.self, forKey: .goal)
        title = try values.decode(String.self, forKey: .title)
        size = try values.decode(GoalSize.self, forKey: .size)
        workspace = try values.decode(WorkspaceKind.self, forKey: .workspace)
        branch = try values.decode(String.self, forKey: .branch)
        tasks = try values.decode([TaskLine].self, forKey: .tasks)
        files = try values.decode([FileStat].self, forKey: .files)
        usage = try values.decode(Usage.self, forKey: .usage)
        left = try values.decode([String].self, forKey: .left)
        generatedAt = try values.decode(Date.self, forKey: .generatedAt)
        fallbacks = try values.decodeIfPresent([String].self, forKey: .fallbacks) ?? []
        meetings = try values.decodeIfPresent([String].self, forKey: .meetings) ?? []
        documents = try values.decodeIfPresent([String].self, forKey: .documents) ?? []
        routing = try values.decodeIfPresent(UsageSplit.self, forKey: .routing)
        large = try values.decodeIfPresent([LargeWork].self, forKey: .large) ?? []
        planningRuns = try values.decodeIfPresent(Int.self, forKey: .planningRuns) ?? 0
        repeats = try values.decodeIfPresent(RepeatedRuns.self, forKey: .repeats) ?? RepeatedRuns()
    }
}

public enum ReportRenderer {
    public static func markdown(_ report: Report) -> String {
        var lines = ["# \(report.title)", ""]
        lines.append(
            "Branch `\(report.branch)` is ready. Nothing was merged into your branch and nothing left this Mac.")
        lines.append("")
        lines.append("## Phases")
        for phase in Phase.allCases {
            let tasks = report.tasks.filter { $0.phase == phase }
            guard !tasks.isEmpty else { continue }
            let done = tasks.allSatisfy { $0.state == "done" }
            lines.append("- [\(done ? "x" : " ")] \(phase.rawValue.capitalized)")
            for task in tasks {
                var line = "  - \(task.id) \(task.title) (\(task.role))"
                if task.attempts > 1 { line += ", \(task.attempts) attempts" }
                if task.reviewRounds > 0 { line += ", \(task.reviewRounds) review rounds" }
                lines.append(line)
            }
        }
        lines.append("")
        lines += files(report)
        lines.append("")
        if !report.fallbacks.isEmpty {
            lines.append("## Steps that used the written checklist")
            lines.append("These gstack skills weren't installed, so the role card's fallback checklist was used:")
            lines.append(contentsOf: report.fallbacks.map { "- \($0)" })
            lines.append("")
        }
        if !report.documents.isEmpty {
            lines.append("## Documents (\(report.documents.count))")
            lines.append("In `~/HQ/scratch/\(report.goal)/docs/`, outside the branch:")
            lines.append(contentsOf: report.documents.map { "- `\($0)`" })
            lines.append("")
        }
        if !report.meetings.isEmpty {
            lines.append("## Decision meetings")
            lines.append(contentsOf: report.meetings.map { "- `\($0)`" })
            lines.append("")
        }
        lines += usage(report)
        lines.append("")
        lines.append("## What's left")
        lines.append(contentsOf: report.left.map { "- \($0)" })
        return lines.joined(separator: "\n") + "\n"
    }

    private static func usage(_ report: Report) -> [String] {
        var lines = ["## Usage", "\(report.usage.toolCalls) tool calls, \(report.usage.tokens) tokens."]
        if report.usage.isIncomplete == true {
            lines.append("The safety hooks of one run failed, so its tool calls may not all be counted.")
        }
        if let routing = report.routing { lines.append("By model size: \(routing.line)") }
        if report.planningRuns > 1 { lines.append("The CEO planned this goal \(report.planningRuns) times.") }
        if let line = report.repeats.line { lines.append(line) }
        if !report.large.isEmpty {
            lines += ["", "### What ran on Large, and why"] + report.large.map { "- \($0.line)" }
        }
        return lines
    }

    private static func files(_ report: Report) -> [String] {
        let added = report.files.compactMap(\.added).reduce(0, +)
        let removed = report.files.compactMap(\.removed).reduce(0, +)
        var lines = ["## Files changed (\(report.files.count), +\(added) −\(removed))"]
        if report.files.isEmpty { lines.append("No files changed.") }
        for file in report.files {
            let counts = file.added.map { "+\($0) −\(file.removed ?? 0)" } ?? "binary"
            lines.append("- `\(file.path)` \(counts)")
        }
        return lines
    }
}
