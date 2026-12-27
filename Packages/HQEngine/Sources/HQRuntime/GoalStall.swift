import Foundation
import HQModel

/// A task as the trial list's goal rows show it (trial-run finding 6).
public struct TaskSummary: Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var role: String
    public var state: TaskState
    public var dependsOn: [String]
    /// Why the task is blocked, when HQ wrote it down.
    public var detail: String?
    /// The model, effort and reason of its last run, or what it would start on.
    public var route: ModelRoute?
    /// The model's name in the CLI's own list.
    public var modelName: String?

    /// "Sonnet 5.6 · Medium · medium effort: everyday code".
    public var modelLine: String? {
        guard let route else { return nil }
        let effort = route.effort.map { " · \($0.rawValue) effort" } ?? ""
        return "\(modelName ?? route.model) · \(route.tier.name)\(effort): \(route.reason)"
    }

    public init(
        id: String, title: String, role: String, state: TaskState, dependsOn: [String] = [], detail: String? = nil
    ) {
        self.id = id
        self.title = title
        self.role = role
        self.state = state
        self.dependsOn = dependsOn
        self.detail = detail
    }

    /// "Working", "Waiting for t1, t2", "Paused by you", …
    public func line(among tasks: [TaskSummary]) -> String {
        switch state {
        case .planned:
            let waiting = dependsOn.filter { id in tasks.first { $0.id == id }?.state != .done }
            return waiting.isEmpty ? "Ready to start" : "Waiting for \(waiting.joined(separator: ", "))"
        case .working: return "Working"
        case .inReview: return "In review"
        case .done: return "Done"
        case .paused: return "Paused by you"
        case .asleep: return "Asleep until the usage limit resets"
        case .failed: return "Failed"
        case .blocked(let reason): return Self.line(reason)
        }
    }

    static func line(_ reason: BlockReason) -> String {
        switch reason {
        case .approval, .question: "Waiting for your answer in the Inbox"
        case .decision: "Waiting for your decision in the Inbox"
        case .hooks: "Stopped: the safety hooks didn't load"
        case .budget: "Paused: the goal's budget ran out"
        case .plan: "Stopped: the plan needs fixing"
        case .git: "Stopped: a merge conflict"
        }
    }

    /// The short reason a stuck task holds others up, or nil when it isn't stuck.
    var stuck: String? {
        switch state {
        case .planned, .working, .inReview, .done: nil
        case .paused: "paused"
        case .asleep: "waits for the usage limit"
        case .failed: "failed"
        case .blocked(.approval), .blocked(.question): "waits for your answer"
        case .blocked(.decision): "waits for your decision"
        case .blocked(.git): "has a merge conflict"
        case .blocked(.hooks): "stopped (safety hooks)"
        case .blocked(.budget): "is out of budget"
        case .blocked(.plan): "needs a new plan"
        }
    }
}

/// Why a running goal isn't moving: nothing is working, and these stuck tasks hold the rest up.
public enum GoalStall {
    /// "Waiting: t5 paused, 4 tasks depend on it". Nil while any task is working or in review, or nothing is stuck.
    public static func reason(_ tasks: [TaskSummary]) -> String? {
        guard !tasks.contains(where: { $0.state == .working || $0.state == .inReview }) else { return nil }
        let parts = tasks.compactMap { task -> String? in
            guard let stuck = task.stuck else { return nil }
            let waiting = dependents(of: task.id, in: tasks).count
            let tail =
                waiting == 0 ? "" : ", \(waiting) \(waiting == 1 ? "task depends" : "tasks depend") on it"
            return "\(task.id) \(stuck)\(tail)"
        }
        return parts.isEmpty ? nil : "Waiting: " + parts.joined(separator: "; ")
    }

    /// Unfinished tasks that depend on `id`, directly or through others.
    static func dependents(of id: String, in tasks: [TaskSummary]) -> Set<String> {
        var found = Set<String>()
        var frontier = [id]
        while let next = frontier.popLast() {
            for task in tasks where task.dependsOn.contains(next) && task.state != .done && !found.contains(task.id) {
                found.insert(task.id)
                frontier.append(task.id)
            }
        }
        return found
    }
}
