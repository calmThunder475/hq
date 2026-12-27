import Foundation
import HQModel
import HQStore

/// Hiring by workload (owner changes, part 2): plain rules over the queue, with no model usage. It never touches the cap.
public enum Hiring {
    public static let waitBeforeHiring: TimeInterval = 10 * 60
    public static let quietBeforeRelease: TimeInterval = 30 * 60

    public enum Decision: Sendable, Equatable {
        /// `waiting`: how many ready tasks made it so.
        case hire(role: String, waiting: Int)
        case release(id: String)
    }

    /// What HR does now. `unfinished` are employees with a task that isn't finished, even one that waits for the owner;
    /// `opened` is when HQ started, for roles whose queue it hasn't seen yet.
    public static func decide(
        _ queue: WorkQueue, staff: [EmployeeRecord], unfinished: Set<String>, opened: Date, now: Date
    ) -> [Decision] {
        hires(queue, staff: staff, now: now) + releases(queue, staff: staff, unfinished, opened: opened, now: now)
    }

    static func hires(_ queue: WorkQueue, staff: [EmployeeRecord], now: Date) -> [Decision] {
        let long = Dictionary(
            grouping: queue.waiting.filter {
                !$0.onlyForSlot && now.timeIntervalSince($0.since) > waitBeforeHiring
            }, by: \.role)
        let room = min(queue.freeSlots, Company.maximumStaff - staff.count)
        guard room > 0 else { return [] }
        return long.filter { role, tasks in
            tasks.count >= 2 && staff.filter { $0.role == role }.count < Company.maximumPerRole
        }.sorted {
            ($0.value.map(\.since).min() ?? now, $0.key) < ($1.value.map(\.since).min() ?? now, $1.key)
        }.prefix(room).map { .hire(role: $0.key, waiting: $0.value.count) }
    }

    static func releases(
        _ queue: WorkQueue, staff: [EmployeeRecord], _ unfinished: Set<String>, opened: Date, now: Date
    ) -> [Decision] {
        let waiting = Set(queue.waiting.map(\.role))
        let seated = Set(queue.seated.compactMap(\.employee))
        return staff.filter { person in
            guard !person.permanent, !waiting.contains(person.role) else { return false }
            guard !seated.contains(person.id), !unfinished.contains(person.id) else { return false }
            let quiet = max(queue.lastWaited[person.role] ?? opened, person.hiredAt)
            return now.timeIntervalSince(quiet) >= quietBeforeRelease
        }.map { .release(id: $0.id) }
    }
}

/// The card that says work is queueing because of the cap. HQ only says so: the cap changes when the owner changes it.
public struct CapAdvice: Sendable, Equatable {
    public static let kind = "cap"
    /// Its row in `questions` belongs to no goal.
    public static let goal = "office"
    public static let waitBeforeSaying: TimeInterval = 10 * 60
    public static let later = "Remind me later"

    /// What earlier tasks took, by role.
    public struct History: Sendable, Equatable {
        public var seconds: [String: TimeInterval]
        public var tokens: [String: Int]

        public init(seconds: [String: TimeInterval] = [:], tokens: [String: Int] = [:]) {
            self.seconds = seconds
            self.tokens = tokens
        }
    }

    public let cap: Int
    public let text: String
    public var keep: String { "Keep \(cap)" }

    /// Nil while nothing has waited ten minutes for a slot alone.
    public static func advise(_ queue: WorkQueue, history: History, now: Date) -> CapAdvice? {
        let stuck = queue.waiting.filter { $0.onlyForSlot && now.timeIntervalSince($0.since) >= waitBeforeSaying }
        guard !stuck.isEmpty, queue.freeSlots == 0 else { return nil }
        let count = queue.waiting.count
        let next = queue.cap + 2
        var text =
            "\(count) \(count == 1 ? "task" : "tasks") waiting. Raising the cap from \(queue.cap) to \(next) would "
        text += sooner(queue, next: next, history: history).map { "finish about \($0) sooner" } ?? "finish sooner"
        text += " but uses your plan's usage faster."
        let tokens = queue.waiting.compactMap { history.tokens[$0.role] }
        if tokens.count == count {
            let total = tokens.reduce(0, +).formatted(
                .number.notation(.compactName).locale(Locale(identifier: "en_US")))
            text += " By earlier tasks, these need about \(total) tokens either way."
        }
        return CapAdvice(cap: queue.cap, text: text + " Raising it stays off until you allow it (gate 4).")
    }

    /// The time saved, when every waiting task's role has a history: the same work over more slots.
    static func sooner(_ queue: WorkQueue, next: Int, history: History) -> String? {
        let roles = queue.waiting.map(\.role)
        let known = roles.compactMap { history.seconds[$0] }
        guard known.count == roles.count else { return nil }
        let work = known.reduce(0, +)
        let saved = work / Double(queue.cap) - work / Double(next)
        switch saved {
        case ..<60: return nil
        case ..<(90 * 60):
            let minutes = Int((saved / 60).rounded())
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        default:
            let hours = Int((saved / 3600).rounded())
            return hours == 1 ? "1 hour" : "\(hours) hours"
        }
    }
}
