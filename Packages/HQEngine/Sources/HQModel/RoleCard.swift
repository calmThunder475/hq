import Foundation

/// The eight departments (owner changes, part 0); Leadership (CEO, Chief of staff) is its own department.
public enum Department: String, Sendable, Codable, CaseIterable {
    case leadership, product, design, engineering, data, business
    case marketingAndSales = "marketing-and-sales"
    case peopleAndAdmin = "people-and-admin"
}

/// Permission letters on a role card (brief §3).
public enum Permission: String, Sendable, Codable, CaseIterable {
    /// Read-only tools.
    case read = "R"
    /// Write documents in HQ's scratch area (`~/HQ/scratch/<goal>/docs/`).
    case documents = "D"
    /// Write in the employee's own worktree.
    case worktree = "W"
    /// Run the workspace toolchain through the Bash allowlist.
    case toolchain = "T"
    /// WebSearch and WebFetch, read only.
    case web = "Web"

    /// The Claude Code built-in tools each letter adds. Paths are narrowed per run (worktree or scratch docs).
    public var tools: Set<String> {
        switch self {
        case .read: ["Read", "Grep", "Glob"]
        case .documents, .worktree: ["Read", "Grep", "Glob", "Edit", "Write"]
        case .toolchain: ["Read", "Grep", "Glob", "Bash"]
        case .web: ["WebSearch", "WebFetch"]
        }
    }
}

/// Which CLI drives the employee. A role card always says Claude Code; the owner gives a role another brain in the
/// Staff window, once that brain is Ready (`BrainSettings`).
public enum Brain: String, Sendable, Codable, CaseIterable {
    case claudeCode = "claude-code"
    case codex
    case gemini
    /// A free model on this Mac, through a runner the owner installed (owner change 20).
    case local
}

/// A role card: `Staff/roles/<role>.md`, YAML front matter plus a Markdown body.
public struct RoleCard: Sendable, Equatable {
    public var role: String
    public var name: String
    public var department: Department
    public var permissions: Set<Permission>
    /// The role slug of the department lead who reviews this role's work and scores its drills.
    public var lead: String
    public var brain: Brain
    public var model: String
    public var accessory: String
    /// Built-in tools; defaults to everything its permissions allow, and may only narrow it.
    public var tools: Set<String>
    public var skills: [String]
    public var phases: [Phase]
    /// The Markdown body after the front matter, passed to the agent with the handbook.
    public var body: String

    public static let requiredSections = [
        "Job", "What good work looks like", "How to hand work back", "Work like a human developer",
        "Fallback checklist",
    ]

    /// Every tool the card's permission letters allow.
    public var permittedTools: Set<String> { permissions.reduce(into: []) { $0.formUnion($1.tools) } }
}
