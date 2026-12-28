import Foundation

/// How big a goal is. The size decides which phases its plan must contain (brief §3).
public enum GoalSize: String, Sendable, Codable, CaseIterable {
    case small = "S"
    case medium = "M"
    case large = "L"
}

/// The company process, in order (brief §3, the phase table).
public enum Phase: String, Sendable, Codable, CaseIterable, Comparable {
    case think, plan, design, build, review, test, ship, reflect

    /// The phase's position in the process, from 0 (think) to 7 (reflect).
    public var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.order < rhs.order }
}

/// One checkable "done when" item: it names a command to run, a file that must exist, or a reviewer check.
public enum DoneWhen: Sendable, Equatable, Codable {
    case command(String)
    case file(String)
    case review(String)

    public var kind: String {
        switch self {
        case .command: "command"
        case .file: "file"
        case .review: "review"
        }
    }

    public var value: String {
        switch self {
        case .command(let value), .file(let value), .review(let value): value
        }
    }

    private enum Key: String, CodingKey { case command, file, review }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        if let value = try container.decodeIfPresent(String.self, forKey: .command) {
            self = .command(value)
        } else if let value = try container.decodeIfPresent(String.self, forKey: .file) {
            self = .file(value)
        } else {
            self = .review(try container.decode(String.self, forKey: .review))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        switch self {
        case .command(let value): try container.encode(value, forKey: .command)
        case .file(let value): try container.encode(value, forKey: .file)
        case .review(let value): try container.encode(value, forKey: .review)
        }
    }
}

/// One task in a CEO plan.
public struct PlanTask: Sendable, Equatable, Codable, Identifiable {
    public var id: String
    public var role: String
    public var title: String
    public var instructions: String
    public var dependsOn: [String]
    public var doneWhen: [DoneWhen]
    public var size: GoalSize
    public var phase: Phase
    public var skill: String?
    /// Path globs the task expects to change, relative to the worktree. Empty means unknown, which serialises the
    /// task against every other task.
    public var touches: [String]

    enum CodingKeys: String, CodingKey {
        case id, role, title, instructions, size, phase, skill, touches
        case dependsOn = "depends_on"
        case doneWhen = "done_when"
    }

    public init(
        id: String, role: String, title: String, instructions: String, dependsOn: [String] = [],
        doneWhen: [DoneWhen], size: GoalSize = .small, phase: Phase, skill: String? = nil, touches: [String] = []
    ) {
        self.id = id
        self.role = role
        self.title = title
        self.instructions = instructions
        self.dependsOn = dependsOn
        self.doneWhen = doneWhen
        self.size = size
        self.phase = phase
        self.skill = skill
        self.touches = touches
    }
}

/// The CEO's plan for a goal, as published in `Packages/HQEngine/Schemas/plan.schema.json`.
public struct Plan: Sendable, Equatable, Codable {
    public var size: GoalSize
    /// Whether the goal has a user interface; it decides the Design phase.
    public var ui: Bool
    public var tasks: [PlanTask]
    /// Whether the goal touches secrets, sign-in or personal data: the Security engineer then joins Test.
    public var touchesSensitive: Bool
    /// The goal whose merged work this one builds on (trial finding 28): HQ starts it only then, from those files.
    public var afterGoal: String?
    /// In a project of the owner's: what the CEO understood of it, in plain words (owner change 23).
    public var understood: String?

    enum CodingKeys: String, CodingKey {
        case size, ui, tasks, understood
        case afterGoal = "after_goal"
        case touchesSensitive = "touches_sensitive"
    }

    public init(size: GoalSize, ui: Bool, tasks: [PlanTask], touchesSensitive: Bool = false) {
        self.size = size
        self.ui = ui
        self.tasks = tasks
        self.touchesSensitive = touchesSensitive
    }

    /// Plans saved before the flag existed don't have it.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        size = try container.decode(GoalSize.self, forKey: .size)
        ui = try container.decode(Bool.self, forKey: .ui)
        tasks = try container.decode([PlanTask].self, forKey: .tasks)
        touchesSensitive = try container.decodeIfPresent(Bool.self, forKey: .touchesSensitive) ?? false
        afterGoal = try container.decodeIfPresent(String.self, forKey: .afterGoal)
        understood = try container.decodeIfPresent(String.self, forKey: .understood)
    }
}

/// A plan that passed validation, with the ordering HQ adds on top of `depends_on`.
public struct ValidatedPlan: Sendable, Equatable {
    public let plan: Plan
    /// Extra "runs after" edges between tasks whose `touches` overlap (or are unknown) and that have no
    /// dependency path between them. Keyed by task id; the value lists the task ids it must wait for.
    public let serialisedAfter: [String: [String]]
    /// True when the plan waits for the owner's **Approve plan** whatever its cost: it works in
    /// a real folder.
    public let needsApproval: Bool

    /// Every task's full set of predecessors: its `depends_on` plus the serialisation edges.
    public func predecessors(of id: String) -> [String] {
        let declared = plan.tasks.first { $0.id == id }?.dependsOn ?? []
        return declared + (serialisedAfter[id] ?? [])
    }
}
