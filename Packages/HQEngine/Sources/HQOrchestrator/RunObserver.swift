import Foundation
import HQAdapters
import HQModel
import Synchronization

/// Counts what a goal uses across its concurrent runs (eng review E3), from the CLIs' own streams: tool calls as they
/// start, tokens message by message.
final class BudgetMeter: Sendable {
    private let state: Mutex<(used: GoalUse, limit: GoalBudget)>

    init(used: GoalUse = GoalUse(), limit: GoalBudget = GoalBudget()) { state = Mutex((used, limit)) }

    func spend(toolCalls: Int = 0, tokens: Int = 0) {
        state.withLock {
            $0.used.toolCalls += toolCalls
            $0.used.tokens += tokens
        }
    }

    /// The owner changed the budget while the goal is worked on.
    func set(_ limit: GoalBudget) { state.withLock { $0.limit = limit } }

    var exceeded: Bool { state.withLock { $0.limit.isExceeded(by: $0.used) } }
}

/// Follows one run's events: the handshake, tool calls against the budget, limits and the result.
struct RunObserver {
    /// The CLI's notice when a hook timed out or exited without a decision (spike run 2).
    static let hookNoVerdict = "hook_no_verdict"
    var check: HandshakeVerifier.Check
    let budget: BudgetMeter
    var handshakeDone = false
    var outcome: RunOutcome?
    var result: RunResult?
    var limit: RateLimit?
    var cliSessionID: String?
    var toolCalls = 0
    /// What the run's messages said they used so far.
    var heard = TokenUsage.zero
    private var messages: Set<String> = []

    let brain: Brain
    let allowed: Set<String>?

    init(
        check: HandshakeVerifier.Check, budget: BudgetMeter, brain: Brain = .claudeCode, allowed: Set<String>? = nil
    ) {
        self.allowed = allowed
        self.brain = brain
        self.check = check
        self.budget = budget
    }

    /// Returns true when HQ must stop the run now (the handshake failed, a hook was lost or the budget ran out).
    mutating func observe(_ event: AgentEvent) -> Bool {
        let handshakeStop = checkHandshake(event)
        if tally(event) || handshakeStop { return true }
        // Another run of this goal, or this one's tokens, may have used up the budget. A finished run just ends.
        guard budget.exceeded, outcome == nil, result == nil else { return false }
        outcome = .overBudget
        return true
    }

    mutating func checkHandshake(_ event: AgentEvent) -> Bool {
        var stop = false
        if !handshakeDone {
            switch check.observe(event) {
            case .pending: break
            case .passed(let info):
                handshakeDone = true
                cliSessionID = info.sessionID
            case .failed(let problems):
                handshakeDone = true
                if outcome == nil { outcome = .handshakeFailed(problems) }
                stop = true
            }
        }
        return stop
    }

    mutating func tally(_ event: AgentEvent) -> Bool {
        var stop = false
        switch event {
        case .informational(let tag, let text) where tag == Self.hookNoVerdict:
            // A hook that answered nothing (it timed out or died) means HQ no longer decides this run's calls.
            if outcome == nil { outcome = .handshakeFailed(["a hook gave no verdict: \(text)"]) }
            stop = true
        case .toolStart(_, let name, _):
            if BrainFence.forbids(name, on: brain, allowed: allowed) {
                if outcome == nil {
                    outcome = .handshakeFailed(["\(brain.title) used \(name), which HQ doesn't allow it"])
                }
                stop = true
            }
            toolCalls += 1
            budget.spend(toolCalls: 1)
        case .usage(let message, let usage) where messages.insert(message).inserted:
            heard += usage
            budget.spend(tokens: usage.total)
        case .rateLimit(let value) where value.isLimited: limit = value
        case .result(let value):
            result = value
            budget.spend(tokens: value.usage.total - heard.total)
            cliSessionID = cliSessionID ?? value.sessionID
        default: break
        }
        return stop
    }
}
