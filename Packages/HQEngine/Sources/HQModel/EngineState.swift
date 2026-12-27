import Foundation

/// Why a task is blocked. Each maps to a row of the recovery table (plan, M2).
public enum BlockReason: String, Sendable, Codable, CaseIterable {
    /// An approval is waiting in the Inbox.
    case approval
    /// A question is waiting in the Inbox.
    case question
    /// The safety hooks didn't load or stopped answering.
    case hooks
    /// The goal's usage budget ran out (E3).
    case budget
    /// A decision meeting's card is waiting for the owner (M4); never decided automatically.
    case decision
    /// The CEO couldn't produce a valid plan; a problem card is waiting.
    case plan
    /// A git or merge problem needs the owner.
    case git
}

/// A task's state: Planned → Working → InReview → Done, or Blocked / Paused / Failed / Asleep.
public enum TaskState: Sendable, Equatable, Codable, Hashable {
    case planned
    case working
    case inReview
    case done
    case blocked(BlockReason)
    case paused
    /// Waiting for a usage-limit reset.
    case asleep
    case failed

    /// The stored form: `state` plus an optional `blocked_reason` column.
    public var storage: (state: String, reason: String?) {
        switch self {
        case .planned: ("planned", nil)
        case .working: ("working", nil)
        case .inReview: ("in_review", nil)
        case .done: ("done", nil)
        case .blocked(let reason): ("blocked", reason.rawValue)
        case .paused: ("paused", nil)
        case .asleep: ("asleep", nil)
        case .failed: ("failed", nil)
        }
    }

    public init?(state: String, reason: String?) {
        switch state {
        case "planned": self = .planned
        case "working": self = .working
        case "in_review": self = .inReview
        case "done": self = .done
        case "paused": self = .paused
        case "asleep": self = .asleep
        case "failed": self = .failed
        case "blocked":
            guard let reason = reason.flatMap(BlockReason.init(rawValue:)) else { return nil }
            self = .blocked(reason)
        default: return nil
        }
    }

    public var isFinished: Bool { self == .done || self == .failed }
}

/// A goal's state.
public enum GoalState: String, Sendable, Codable, CaseIterable {
    case planning
    /// Waiting for the owner's Approve plan.
    case awaitingApproval = "awaiting_approval"
    case running
    /// New starts paused by the goal's usage budget (E3).
    case budgetPaused = "budget_paused"
    /// Every task finished; the Report is ready for Merge or Discard.
    case readyToMerge = "ready_to_merge"
    case merged
    case discarded
    case failed
}

/// Where a goal works (plan, M2 "Worktrees").
public enum WorkspaceKind: String, Sendable, Codable {
    /// An existing git repo of the owner's; HQ works in its own clone.
    case git
    /// An existing folder without git; HQ works in a scratch copy with backups (gate 1 d4).
    case folder
    /// No workspace: a fresh repo under `~/HQ/work/<goal>/`.
    case none
}
