import Foundation
import HQAdapters
import HQModel
import Synchronization

/// What a live run is doing now, from its last stream event. Kept in memory only: the office draws it.
public struct RunPulse: Sendable, Equatable {
    public enum Doing: String, Sendable { case reading, writing, thinking }

    /// The run's row in `sessions`.
    public let session: String
    public let goal: String
    public let task: String
    public let role: String
    /// Who it is; the role itself for its permanent employee.
    public let employee: String
    public let purpose: RunPurpose
    public var doing = Doing.thinking
    public var heard: Date
    /// Tools that have started and not yet answered.
    public var openTools: Set<String> = []
    /// A held call: the run ends, and the owner answers it.
    public var isHeld = false
    public var hasFailed = false

    public init(
        session: String, goal: String, task: String, role: String, employee: String? = nil, purpose: RunPurpose,
        heard: Date
    ) {
        self.session = session
        self.goal = goal
        self.task = task
        self.role = role
        self.employee = employee ?? role
        self.purpose = purpose
        self.heard = heard
    }

    static let readers: Set = ["Read", "Grep", "Glob", "LS", "NotebookRead", "WebFetch", "WebSearch"]

    public mutating func hear(_ event: AgentEvent, at now: Date) {
        heard = now
        switch event {
        case .toolStart(let id, let name, _):
            openTools.insert(id)
            doing = Self.readers.contains(name) ? .reading : .writing
        case .toolResult(let id, _, _):
            openTools.remove(id)
            doing = .reading
        case .text: doing = .writing
        case .other(let kind) where kind.contains("thinking"): doing = .thinking
        case .result(let result):
            openTools = []
            hasFailed = result.isError && !isHeld
        case .exited: openTools = []
        case .informational(let tag, _) where tag == RunObserver.hookNoVerdict: hasFailed = true
        default: break  // it was heard from, and that is all this says
        }
    }
}

/// The runs in flight, so Pause and Emergency stop can end them and the office can show them.
final class LiveRuns: Sendable {
    private let runs = Mutex<[String: AgentRun]>([:])
    private let beats = Mutex<[String: RunPulse]>([:])

    static func key(_ goal: String, _ task: String) -> String { "\(goal)/\(task)" }

    func add(_ run: AgentRun, _ pulse: RunPulse) {
        let key = Self.key(pulse.goal, pulse.task)
        runs.withLock { $0[key] = run }
        beats.withLock { $0[key] = pulse }
    }

    func remove(goal: String, task: String) {
        let key = Self.key(goal, task)
        _ = runs.withLock { $0.removeValue(forKey: key) }
        _ = beats.withLock { $0.removeValue(forKey: key) }
    }

    func hear(_ event: AgentEvent, goal: String, task: String, held: Bool, at now: Date) {
        beats.withLock { beats in
            if held { beats[Self.key(goal, task)]?.isHeld = true }
            beats[Self.key(goal, task)]?.hear(event, at: now)
        }
    }

    /// Every live run, in a steady order.
    var pulses: [RunPulse] { beats.withLock { $0.values.sorted { $0.session < $1.session } } }

    @discardableResult
    func stop(goal: String, task: String) -> Bool {
        guard let run = runs.withLock({ $0[Self.key(goal, task)] }) else { return false }
        run.stop()
        return true
    }

    /// Stops every run of one goal, its planning run included.
    func stop(goal: String) {
        runs.withLock { runs in runs.filter { $0.key.hasPrefix("\(goal)/") }.map(\.value) }.forEach { $0.stop() }
    }

    func stopAll() -> Int {
        let all = runs.withLock { Array($0.values) }
        all.forEach { $0.stop() }
        return all.count
    }
}

extension Orchestrator {
    /// What every live run is doing now.
    nonisolated public var pulses: [RunPulse] { live.pulses }
}
