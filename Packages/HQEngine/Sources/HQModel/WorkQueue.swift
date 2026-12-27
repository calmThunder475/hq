import Foundation

/// How much of the working time a project gets while others also have work (owner changes, part 2).
public enum ProjectPriority: String, Sendable, Codable, CaseIterable {
    case high, normal, low

    public var share: Int {
        switch self {
        case .high: 3
        case .normal: 2
        case .low: 1
        }
    }
}

/// A working slot in use: one task, and who does it.
public struct Seat: Sendable, Equatable, Identifiable {
    public let id: Int
    public let goal: String
    public let task: String
    public let role: String
    public let project: String
    /// Nil when nobody in particular is needed: planning, or an office with no staff list.
    public let employee: String?
    public let since: Date

    public init(
        id: Int, goal: String, task: String, role: String, project: String, employee: String?, since: Date
    ) {
        self.id = id
        self.goal = goal
        self.task = task
        self.role = role
        self.project = project
        self.employee = employee
        self.since = since
    }
}

/// The working slots at one moment: what HR and the Chief of staff look at.
public struct WorkQueue: Sendable, Equatable {
    /// A task that could start now.
    public struct Waiting: Sendable, Equatable {
        public let goal: String
        public let task: String
        public let role: String
        public let project: String
        public let since: Date
        /// Someone could do it now, so it waits only for a working slot.
        public let onlyForSlot: Bool

        public init(goal: String, task: String, role: String, project: String, since: Date, onlyForSlot: Bool) {
            self.goal = goal
            self.task = task
            self.role = role
            self.project = project
            self.since = since
            self.onlyForSlot = onlyForSlot
        }
    }

    public var waiting: [Waiting]
    public var seated: [Seat]
    public var cap: Int
    /// When a task of each role last waited; a role that isn't here hasn't had one since HQ started.
    public var lastWaited: [String: Date]

    public init(waiting: [Waiting] = [], seated: [Seat] = [], cap: Int = 3, lastWaited: [String: Date] = [:]) {
        self.waiting = waiting
        self.seated = seated
        self.cap = cap
        self.lastWaited = lastWaited
    }

    public var freeSlots: Int { max(0, cap - seated.count) }
}
