import Foundation
import GRDB
import HQModel
import HQOrchestrator
import HQStore

/// What happened while the owner was away, for one notification (CEO E2, owner change 13).
public struct Digest: Sendable, Equatable {
    public var reports = 0
    /// Everything that waits for the owner now, Reports aside.
    public var waiting = 0
    /// Tasks that failed or stopped with a problem HQ can't solve.
    public var stuck = 0
    public var hitLimit = false
    public var sleptAtWork = false
    public var tokens = 0
    /// How often the CEO decided for the owner, by subject.
    public var decisions: [DecisionTopic: Int] = [:]

    public static let title = "While you were away"

    public var body: String {
        var facts: [String] = []
        if reports > 0 { facts.append("\(reports) \(reports == 1 ? "Report" : "Reports") ready") }
        if waiting > 0 { facts.append("\(waiting) waiting for you") }
        if stuck > 0 { facts.append("\(stuck) \(stuck == 1 ? "task" : "tasks") stuck") }
        var lines = facts.isEmpty ? [] : [facts.joined(separator: ", ") + "."]
        if hitLimit { lines.append("Your usage limit stopped work for a while.") }
        if sleptAtWork { lines.append("Work paused while the Mac slept.") }
        if !decisions.isEmpty {
            let parts = decisions.sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }
                .map { "\($0.value) \($0.key.counted($0.value))" }
            lines.append("The CEO decided for you: \(parts.joined(separator: ", ")).")
        }
        if tokens > 0 { lines.append("\(tokens.formatted(.number.notation(.compactName))) tokens used.") }
        return lines.joined(separator: " ")
    }
}

extension DecisionTopic {
    /// "3 plan changes": the subject after a number.
    func counted(_ count: Int) -> String {
        let (one, many) =
            switch self {
            case .plan, .bigGoal: ("plan", "plans")
            case .replan, .planScope: ("plan change", "plan changes")
            case .meeting: ("meeting", "meetings")
            case .modelSize: ("model size", "model sizes")
            case .temporaryStaff, .permanentStaff: ("hire", "hires")
            case .trainingWording, .trainingRules: ("training change", "training changes")
            default: ("question", "questions")
            }
        return count == 1 ? one : many
    }
}

extension Office {
    /// What happened between two moments; nil when nothing did. Something that already waited before is counted, but is
    /// no news by itself.
    public func digest(since: Date, until: Date, sleptAtWork: Bool = false) throws -> Digest? {
        try store.read { db in
            let period = Column("timestamp") >= since && Column("timestamp") <= until
            func happened(_ kinds: [String]) throws -> [EventRecord] {
                try EventRecord.filter(
                    period && kinds.contains(Column("kind")) && Column("goal_id") != DemoGoal.id
                ).fetchAll(db)
            }
            var digest = Digest(sleptAtWork: sleptAtWork)
            digest.reports = Set(try happened(["goal.ready_to_merge"]).compactMap(\.goalId)).count
            digest.hitLimit = try !happened(["task.asleep"]).isEmpty
            let trouble = Set(
                try happened(["task.failed", "task.blocked"]).map { "\($0.goalId ?? "")/\($0.taskId ?? "")" })
            digest.stuck = try TaskRecord.fetchAll(db)
                .filter { trouble.contains("\($0.goalId)/\($0.id)") && $0.isStuck }.count
            digest.waiting = try OwnerItem.all(db).filter { $0.kind != .report && $0.goal != DemoGoal.id }.count
            let asked = Column("created_at") >= since && Column("goal_id") != DemoGoal.id
            let isNew =
                try ApprovalRecord.filter(asked && Column("state") == ApprovalRecord.State.pending.rawValue)
                .fetchCount(db) > 0
                || QuestionRecord.filter(asked && Column("state") == "pending").fetchCount(db) > 0
                || !happened(["goal.planned"]).isEmpty && digest.waiting > 0
            guard digest.reports > 0 || digest.stuck > 0 || digest.hitLimit || sleptAtWork || isNew else { return nil }
            let decided = try DecisionRecord.filter(Column("created_at") >= since && Column("overturned_at") == nil)
                .fetchAll(db)
            digest.decisions = Dictionary(grouping: decided, by: \.topic).mapValues(\.count)
            digest.tokens =
                try Int.fetchOne(
                    db,
                    sql: """
                        SELECT SUM(input_tokens + output_tokens + cache_write_tokens + cache_read_tokens) FROM usage
                        WHERE timestamp >= ? AND timestamp <= ? AND goal_id <> ?
                        """, arguments: [since, until, DemoGoal.id]) ?? 0
            return digest
        }
    }
}

extension TaskRecord {
    /// Stopped with a problem that has no card of its own to answer.
    fileprivate var isStuck: Bool {
        switch taskState {
        case .failed, .blocked(.hooks), .blocked(.budget), .blocked(.git): true
        default: false
        }
    }
}

/// Signs of the owner and of the Mac. The app's comes from macOS, the tests' from a script.
public enum PresenceSign: Sendable, Equatable {
    /// A key or a click in HQ, or an answer to a notification.
    case input
    /// The screen was unlocked, or HQ came to the front.
    case back
    case macSleeps
    case macWakes
}

@MainActor public protocol PresenceSource: AnyObject {
    func start(_ onSign: @escaping @MainActor (PresenceSign) -> Void)
}

/// Notices when an unattended hour or more is over. It keeps only the time of the last sign, and only while HQ runs.
public struct AwayWatch: Sendable {
    public static let shortest: TimeInterval = 60 * 60
    private var last: Date
    /// This period had its digest.
    private var isTold = false

    public init(since: Date) { last = since }

    /// The period that ends with the owner's sign, if it has something to tell.
    public mutating func ownerIsHere(at now: Date) -> DateInterval? {
        defer { (last, isTold) = (now, false) }
        return period(at: now)
    }

    /// The night shift ended or the Mac woke up: the period can be told, and goes on until the owner is there.
    public mutating func moment(at now: Date) -> DateInterval? {
        let period = period(at: now)
        if period != nil { isTold = true }
        return period
    }

    /// Nothing had happened, so what comes later in the same period still counts.
    public mutating func nothingToTell(_ period: DateInterval) {
        if period.start == last { isTold = false }
    }

    private func period(at now: Date) -> DateInterval? {
        guard !isTold, now.timeIntervalSince(last) >= Self.shortest else { return nil }
        return DateInterval(start: last, end: now)
    }
}
