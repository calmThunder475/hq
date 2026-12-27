import Foundation

extension Brain {
    public var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .local: "Local model"
        }
    }

    /// Whose account it signs in with.
    public var account: String {
        switch self {
        case .claudeCode: "Claude"
        case .codex: "ChatGPT"
        case .gemini: "Google"
        case .local: "no"
        }
    }

    /// The program's name on this Mac.
    public var command: String {
        switch self {
        case .claudeCode: "claude"
        case .codex: "codex"
        case .gemini: "gemini"
        case .local: "ollama"
        }
    }

    /// The brains that need the owner's yes before HQ looks at them at all.
    public static let others: [Brain] = [.codex, .gemini, .local]
    /// The ones a person can use mainly. A local model only helps out.
    public static let mains: [Brain] = [.claudeCode, .codex, .gemini]
}

/// What the owner chose about brains (owner changes 19 and 20), as stored. Each service is here once, so there is one
/// account per service: HQ has no way to add a second one, or to change accounts when a limit is reached.
public struct BrainSettings: Sendable, Equatable, Codable {
    /// Turned on by the owner in HQ: that press is the gate 4 yes for the tool.
    public private(set) var turnedOn: Set<Brain> = []
    /// The main brain first, then who takes over when a plan is used up.
    public private(set) var order: [Brain] = [.claudeCode]
    /// The brain a role works with, where it isn't the main one.
    public var roles: [String: Brain] = [:]
    /// The owner answered "Your brains" at first launch.
    public var asked = false
    /// Which of the runner's models; nil takes its first one that can use tools.
    public var localModel: String?

    public init() {}

    enum CodingKeys: String, CodingKey { case turnedOn, order, roles, asked, localModel }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        turnedOn = try values.decodeIfPresent(Set<Brain>.self, forKey: .turnedOn) ?? []
        roles = try values.decodeIfPresent([String: Brain].self, forKey: .roles) ?? [:]
        asked = try values.decodeIfPresent(Bool.self, forKey: .asked) ?? false
        localModel = try values.decodeIfPresent(String.self, forKey: .localModel)
        let saved = try values.decodeIfPresent([Brain].self, forKey: .order)
        order = Self.tidy(saved ?? [.claudeCode] + Brain.allCases.filter(turnedOn.contains))
    }

    /// The brain everyone works with unless something else is said.
    public var main: Brain { order[0] }

    public func isOn(_ brain: Brain) -> Bool {
        brain == .claudeCode ? order.contains(brain) : turnedOn.contains(brain)
    }

    /// The order as the owner put it. One that is left out is off, and every role that had it goes back to the main one.
    public mutating func put(_ new: [Brain]) {
        order = Self.tidy(new)
        turnedOn.formIntersection(order)
        roles = roles.filter { order.contains($0.value) }
    }

    /// Turning one off also takes it from the order and from every role. The last brain that can be the main one stays.
    public mutating func turn(_ brain: Brain, on isOn: Bool) {
        if isOn {
            if brain != .claudeCode { turnedOn.insert(brain) }
            if !order.contains(brain) { order.append(brain) }
        } else {
            put(order.filter { $0 != brain })
            turnedOn.remove(brain)
        }
    }

    /// Each brain once, and a local model never first.
    private static func tidy(_ wanted: [Brain]) -> [Brain] {
        let once = wanted.reduce(into: [Brain]()) { if !$0.contains($1) { $0.append($1) } }
        guard let main = once.first(where: Brain.mains.contains) else { return [.claudeCode] + once }
        return [main] + once.filter { $0 != main }
    }
}

extension StaffLibrary {
    /// Why a role has no brain to choose; nil when the owner may choose.
    public func brainLock(_ role: String, main: Brain = .claudeCode) -> String? {
        guard role == "ceo" || isReviewer(role) else { return nil }
        let who = role == "ceo" ? "The CEO" : "A reviewer"
        guard main != .claudeCode else {
            return "\(who) stays on Claude Code, because only its steps can be checked by HQ before they happen."
        }
        return "\(who) works on \(main.title), your main brain, and only reads there: HQ can't check its steps before "
            + "they happen."
    }

    /// Whoever checks others' work: the leads, the Tech lead and QA.
    public func isReviewer(_ role: String) -> Bool {
        ["tech-lead", "qa-engineer"].contains(role) || cards.values.contains { $0.lead == role && $0.role != role }
    }

    /// The staff as they can work with these brains. Without Claude Code as the main one the CEO and the reviewers only
    /// read, so the CEO gives what must be written or run to others; without Claude Code at all nobody reads the web.
    public func fitted(main: Brain, hasWeb: Bool) -> StaffLibrary {
        guard main != .claudeCode || !hasWeb else { return self }
        var fitted = self
        for (role, card) in cards {
            let onlyReads = main != .claudeCode && brainLock(role) != nil
            var card = card
            card.permissions = onlyReads ? [.read] : card.permissions.subtracting(hasWeb ? [] : [.web])
            card.tools = onlyReads ? Permission.read.tools : card.tools.intersection(card.permittedTools)
            fitted.cards[role] = card
        }
        return fitted
    }
}
