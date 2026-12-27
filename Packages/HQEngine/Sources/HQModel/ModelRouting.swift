import Foundation

/// What a run is, as the router's rules table sees it (owner change 7).
public enum WorkKind: String, Sendable, Codable, CaseIterable, CodingKeyRepresentable {
    case chore
    case smallPlanning = "small-planning"
    case code, tests, writing, research, data, question
    case meetingPosition = "meeting-position"
    case training, review
    case largePlanning = "large-planning"
    case architecture
    case riskyReview = "risky-review"
    case securityReview = "security-review"
    case finalReview = "final-review"
    case replan
    case meetingSummary = "meeting-summary"
    case decisionCard = "decision-card"
    /// The CEO looks again before the owner is asked, or changes more than one task.
    case escalation
    /// Nothing in the table fits: the role card's own tier decides.
    case other

    /// The owner's rules table; nil means the role card's tier.
    public var rule: ModelTier? {
        switch self {
        case .chore: .small
        case .smallPlanning, .code, .tests, .writing, .research, .data, .question, .meetingPosition, .training,
            .review, .replan:
            .medium
        case .largePlanning, .architecture, .riskyReview, .securityReview, .finalReview, .meetingSummary,
            .decisionCard, .escalation:
            .large
        case .other: nil
        }
    }

    /// In words, for the reason on a task card.
    public var words: String {
        switch self {
        case .chore: "a chore"
        case .smallPlanning: "planning a small goal"
        case .code: "everyday code"
        case .tests: "testing"
        case .writing: "writing"
        case .research: "research"
        case .data: "data work"
        case .question: "a quick question"
        case .meetingPosition: "a meeting position"
        case .training: "training"
        case .review: "a small review"
        case .largePlanning: "planning a larger goal"
        case .architecture: "architecture"
        case .riskyReview: "a large or risky review"
        case .securityReview: "a security review"
        case .finalReview: "the final review before your project"
        case .replan: "re-planning after failed attempts"
        case .meetingSummary: "a meeting summary"
        case .decisionCard: "a decision card"
        case .escalation: "a second look before asking you"
        case .other: "this role's usual work"
        }
    }

    /// Work the router may move a tier down, near a usage limit or after a run of first-time passes.
    public var canStepDown: Bool { rule == .medium && self != .replan }
}

/// One run's work: its kind, and what else the router weighs.
public struct Work: Sendable, Equatable, Codable {
    public var kind: WorkKind
    public var size: GoalSize
    /// A real project, or security, legal, money or personal-data words in the task.
    public var risky: Bool

    public init(kind: WorkKind, size: GoalSize = .small, risky: Bool = false) {
        self.kind = kind
        self.size = size
        self.risky = risky
    }
}

/// What the router chose for a run, and why.
public struct ModelRoute: Sendable, Equatable, Codable {
    public var kind: WorkKind
    public var tier: ModelTier
    public var model: String
    public var effort: Effort?
    public var reason: String
    public var pinned: Bool

    public init(
        kind: WorkKind, tier: ModelTier, model: String, effort: Effort?, reason: String, pinned: Bool = false
    ) {
        self.kind = kind
        self.tier = tier
        self.model = model
        self.effort = effort
        self.reason = reason
        self.pinned = pinned
    }
}

/// The owner's pin: this employee, project or task always runs on this model.
public struct ModelPin: Sendable, Equatable, Codable, Identifiable {
    public enum Scope: String, Sendable, Codable, CaseIterable { case task, employee, project }
    public var scope: Scope
    /// A role slug, a project name, or `<goal>/<task>`.
    public var target: String
    public var model: String

    public var id: String { "\(scope.rawValue):\(target)" }

    public init(scope: Scope, target: String, model: String) {
        self.scope = scope
        self.target = target
        self.model = model
    }
}

/// Settings → Models, as stored.
public struct RouterSettings: Sendable, Equatable, Codable {
    /// `allLarge` is the eval comparison's baseline.
    public enum Mode: String, Sendable, Codable { case routed, allLarge }

    public var mode = Mode.routed
    /// The owner's model for a tier, over the one HQ picks from the CLI's list.
    public var models: [ModelTier: String] = [:]
    public var efforts: [ModelTier: Effort] = [.small: .low, .medium: .medium, .large: .high]
    /// The least tier for a kind of work. The router never goes under one, and neither does a pin.
    public var floors: [WorkKind: ModelTier] = Self.defaultFloors
    public var pins: [ModelPin] = []
    /// The share of a usage window after which non-critical work prefers smaller models.
    public var nearLimit = 0.8

    public static let defaultFloors: [WorkKind: ModelTier] = [
        .securityReview: .large, .finalReview: .large, .decisionCard: .large,
    ]

    public init() {}

    /// The pin for a run: the task's own, then the employee's, then the project's.
    public func pin(employee: String, project: String, task: String) -> ModelPin? {
        let wanted: [(ModelPin.Scope, String)] = [(.task, task), (.employee, employee), (.project, project)]
        return wanted.lazy.compactMap { scope, target in
            pins.first { $0.scope == scope && $0.target == target }
        }.first
    }
}

/// How one kind of work went on its first try, for one role in one project.
public struct FirstTry: Sendable, Equatable {
    public var tier: ModelTier
    public var passed: Bool

    public init(tier: ModelTier, passed: Bool) {
        self.tier = tier
        self.passed = passed
    }
}

/// Learning to step down: five first-time QA passes in a row try the tier below next time; when fewer than 4 of
/// the last 5 pass there, the work moves back up and starts counting again.
public enum StepDown {
    public static let streak = 5
    public static let keepRate = 0.8

    /// The tier for the next task of this kind, from its results in order. Results on another tier than the one
    /// expected (a pin, a tight usage window) say nothing about it and are left out.
    public static func tier(from base: ModelTier, results: [FirstTry]) -> ModelTier {
        var current = base
        var recent: [Bool] = []
        for result in results where result.tier == current {
            recent = (recent + [result.passed]).suffix(streak)
            if current < base, !result.passed, let above = current.above {
                let rate = Double(recent.filter { $0 }.count) / Double(recent.count)
                if rate < keepRate {
                    current = above
                    recent = []
                }
            } else if recent.count == streak, recent.allSatisfy({ $0 }), let down = current.below {
                current = down
                recent = []
            }
        }
        return current
    }
}

/// Everything one routing decision weighs.
public struct RoutingInput: Sendable {
    public var work: Work
    public var employee: String
    public var project: String
    /// `<goal>/<task>`.
    public var task: String
    /// The role card's `model:`, now its default tier.
    public var cardModel: String?
    /// Earlier results for this kind of work, role and project.
    public var history: [FirstTry] = []
    /// The tier a step up raised this task to, and why.
    public var raised: (tier: ModelTier, why: String)?
    /// Characters of prompt the run starts with.
    public var context = 0
    public var nearLimit = false

    public init(work: Work, employee: String, project: String, task: String, cardModel: String? = nil) {
        self.work = work
        self.employee = employee
        self.project = project
        self.task = task
        self.cardModel = cardModel
    }
}

/// The rules, as a pure function: table, results, usage window, step up, floor, pin.
public enum RoutingRules {
    /// More prompt than this never goes to the Small tier (about 50,000 tokens).
    public static let smallContext = 200_000

    public static func route(_ input: RoutingInput, settings: RouterSettings, catalog: ModelCatalog) -> ModelRoute {
        let kind = input.work.kind
        if settings.mode == .allLarge {
            return finish(.large, "everything on Large, for comparison", input, settings, catalog)
        }
        let (free, why) = unpinned(input, settings: settings, catalog: catalog)
        guard let pin = settings.pin(employee: input.employee, project: input.project, task: input.task) else {
            return finish(free, why, input, settings, catalog)
        }
        let name = catalog.name(pin.model)
        let pinned = catalog.tier(of: pin.model)
        if let floor = settings.floors[kind], (pinned ?? .small) < floor {
            let refusal = "your pin to \(name) is below the \(floor.name) floor for \(kind.words)"
            return finish(free, refusal, input, settings, catalog)
        }
        let tier = pinned ?? free
        var reason = "you pinned \(name) for this \(pin.scope.rawValue)"
        if tier > free { reason += "; \(free.name) would do" }
        return ModelRoute(
            kind: kind, tier: tier, model: pin.model, effort: effort(tier, pin.model, input.work, settings, catalog),
            reason: reason, pinned: true)
    }

    static func unpinned(_ input: RoutingInput, settings: RouterSettings, catalog: ModelCatalog) -> (
        ModelTier, String
    ) {
        let kind = input.work.kind
        let card = input.cardModel.flatMap(catalog.tier(of:)) ?? .medium
        let base = kind.rule ?? card
        var (tier, why) = (base, kind.words)
        if kind.canStepDown, !input.work.risky {
            let learned = StepDown.tier(from: base, results: input.history)
            if learned < tier { (tier, why) = (learned, "\(why), which passes first time on smaller models") }
            if input.nearLimit, let down = tier.below {
                (tier, why) = (down, "\(kind.words), one size down near your usage limit")
            }
        }
        if tier == .small, input.context > smallContext {
            (tier, why) = (.medium, "\(why), with a lot to read")
        }
        if let raised = input.raised, raised.tier > tier { (tier, why) = (raised.tier, "moved up: \(raised.why)") }
        if let floor = settings.floors[kind], floor > tier { tier = floor }
        return (tier, why)
    }

    private static func finish(
        _ tier: ModelTier, _ why: String, _ input: RoutingInput, _ settings: RouterSettings, _ catalog: ModelCatalog
    ) -> ModelRoute {
        let model = settings.models[tier] ?? catalog.pick(tier)?.value ?? "sonnet"
        return ModelRoute(
            kind: input.work.kind, tier: tier, model: model,
            effort: effort(tier, model, input.work, settings, catalog), reason: why)
    }

    /// The tier's effort, one step more for a risky or large piece of work, within what the model takes.
    private static func effort(
        _ tier: ModelTier, _ model: String, _ work: Work, _ settings: RouterSettings, _ catalog: ModelCatalog
    ) -> Effort? {
        var wanted = settings.efforts[tier] ?? .medium
        if tier == .medium, work.risky || work.size == .large, wanted < .high { wanted = .high }
        return catalog.effort(wanted, for: model)
    }
}

/// A rough, comparable measure of usage: tokens weighted by kind and by tier, in "Large input tokens". The
/// weights follow the shape of Claude's public price list (December 2026); they only feed estimates.
public enum UsageUnits {
    public static let tiers: [ModelTier: Double] = [.small: 0.1, .medium: 0.5, .large: 1]

    public static func large(input: Int, output: Int, cacheWrite: Int, cacheRead: Int) -> Double {
        Double(input) + 5 * Double(output) + 2 * Double(cacheWrite) + 0.05 * Double(cacheRead)
    }
}
