import Foundation
import HQModel

/// The working slots every goal shares: never more live tasks than the cap, one task at a time per employee, and a
/// fair share for each project by its priority. A project that has waited half an hour gets the next free slot.
public actor WorkSlots {
    public static let longestWait: TimeInterval = 30 * 60

    struct Ask: Sendable {
        var goal: String
        var task: String
        var role: String
        var project: String
        /// Earlier phases first.
        var order: Int
        var needsEmployee = true
        /// Who did this task before.
        var preferred: String?
        /// The largest tasks go to the best of the role.
        var isHard = false

        var key: String { "\(goal)/\(task)" }
    }

    private struct Waiter {
        let ask: Ask
        let since: Date
        let number: Int
        var continuation: CheckedContinuation<Seat?, Never>?
    }

    private let cap: Int
    private let clock: any EngineClock
    /// Who has each role. Nil: no staff list, so only the cap counts (the demo, engine tests).
    private var staff: [String: [String]]?
    private var priorities: [String: ProjectPriority] = [:]
    private var waiters: [String: Waiter] = [:]
    /// Given out before their task came to fetch them.
    private var ready: [String: Seat] = [:]
    private var seated: [Int: Seat] = [:]
    private var lastWaited: [String: Date] = [:]
    private var number = 0
    /// Each project's turn: the lowest goes next, and a turn costs less the higher its priority.
    private var turns: [String: Double] = [:]
    private var turn = 0.0
    private var lastServed: [String: Date] = [:]

    init(cap: Int, clock: any EngineClock, staff: [String: [String]]? = nil) {
        self.cap = cap
        self.clock = clock
        self.staff = staff
    }

    public func setStaff(_ staff: [String: [String]]) {
        self.staff = staff
        fill()
    }

    public func setPriorities(_ priorities: [String: ProjectPriority]) { self.priorities = priorities }

    func ask(_ asks: [Ask]) {
        let now = clock.now()
        for ask in asks where waiters[ask.key] == nil {
            number += 1
            waiters[ask.key] = Waiter(ask: ask, since: now, number: number)
        }
        fill()
    }

    /// The task's slot, when its turn comes; nil when it was withdrawn.
    func seat(goal: String, task: String) async -> Seat? {
        let key = "\(goal)/\(task)"
        if let seat = ready.removeValue(forKey: key) { return seat }
        guard waiters[key] != nil else { return nil }
        return await withCheckedContinuation { waiters[key]?.continuation = $0 }
    }

    func give(back seat: Seat) {
        seated[seat.id] = nil
        fill()
    }

    /// Takes tasks out of the queue: one, a goal's, or everything.
    func withdraw(goal: String? = nil, task: String? = nil) {
        let now = clock.now()
        for (key, waiter) in waiters
        where (goal == nil || waiter.ask.goal == goal) && (task == nil || waiter.ask.task == task) {
            waiters[key] = nil
            lastWaited[waiter.ask.role] = now
            waiter.continuation?.resume(returning: nil)
        }
    }

    public func queue() -> WorkQueue {
        let waiting = waiters.values.sorted { ($0.since, $0.number) < ($1.since, $1.number) }.map {
            WorkQueue.Waiting(
                goal: $0.ask.goal, task: $0.ask.task, role: $0.ask.role, project: $0.ask.project, since: $0.since,
                onlyForSlot: canStart($0.ask))
        }
        return WorkQueue(
            waiting: waiting, seated: seated.values.sorted { $0.id < $1.id }, cap: cap, lastWaited: lastWaited)
    }

    // MARK: Whose turn

    private func fill() {
        while seated.count < cap, let next = next() {
            let now = clock.now()
            number += 1
            let ask = next.ask
            let seat = Seat(
                id: number, goal: ask.goal, task: ask.task, role: ask.role, project: ask.project,
                employee: ask.needsEmployee ? employee(for: ask) : nil, since: now)
            waiters[ask.key] = nil
            seated[seat.id] = seat
            lastWaited[ask.role] = now
            lastServed[ask.project] = now
            turn = place(ask.project)
            turns[ask.project] = turn + 1 / Double((priorities[ask.project] ?? .normal).share)
            if let continuation = next.continuation {
                continuation.resume(returning: seat)
            } else {
                ready[ask.key] = seat
            }
        }
    }

    /// A project that comes back after a pause starts level with the others, not with turns saved up.
    private func place(_ project: String) -> Double { max(turns[project] ?? 0, turn) }

    private func next() -> Waiter? {
        let now = clock.now()
        let able = waiters.values.filter { canStart($0.ask) }
        let projects = Dictionary(grouping: able, by: \.ask.project)
        // Waiting since its oldest task was ready, or since its last turn.
        let since = projects.mapValues { waiters in waiters.map(\.since).min() ?? now }
            .merging(lastServed) { oldest, served in max(oldest, served) }.filter { projects[$0.key] != nil }
        let starved = since.filter { now.timeIntervalSince($0.value) >= Self.longestWait }
        let project =
            starved.min { ($0.value, $0.key) < ($1.value, $1.key) }?.key
            ?? projects.keys.min { (place($0), since[$0] ?? now, $0) < (place($1), since[$1] ?? now, $1) }
        return project.flatMap { projects[$0] }?.min {
            ($0.ask.order, $0.since, $0.number) < ($1.ask.order, $1.since, $1.number)
        }
    }

    private func canStart(_ ask: Ask) -> Bool {
        !ask.needsEmployee || staff == nil || employee(for: ask) != nil
    }

    /// Someone of the role who is free: whoever did the task before, else the first in the staff list, which is the
    /// permanent employee, the one with drill scores. While a hard task of the role waits, an easy one leaves that
    /// person free for it.
    private func employee(for ask: Ask) -> String? {
        let busy = Set(seated.values.compactMap(\.employee))
        let free = (staff?[ask.role] ?? []).filter { !busy.contains($0) }
        if let before = free.first(where: { $0 == ask.preferred }) { return before }
        let hardWaits = waiters.values.contains { $0.ask.role == ask.role && $0.ask.isHard && $0.ask.key != ask.key }
        return !ask.isHard && hardWaits ? free.last : free.first
    }
}
