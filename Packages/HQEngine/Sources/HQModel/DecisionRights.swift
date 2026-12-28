import Foundation

/// Something that gets decided while the office works, and whose call it is (owner change 13, plan part 14).
public enum DecisionTopic: String, Sendable, Codable, CaseIterable {
    // Always the owner's. No setting moves these.
    case money
    case leavingOffice = "leaving-office"
    case mainBranch = "main-branch"
    case irreversible
    case permissions
    case outsideWorkspace = "outside-workspace"
    case licences
    case rules
    case officeItems = "office-items"
    case projects
    case privateFiles = "private-files"
    // The owner's, unless they hand it to the CEO.
    case bigGoal = "big-goal"
    case web
    case permanentStaff = "permanent-staff"
    case planScope = "plan-scope"
    case trainingRules = "training-rules"
    case unsure
    // The CEO's, unless the owner asks to be asked.
    case plan
    case replan
    case question
    case meeting
    case modelSize = "model-size"
    case temporaryStaff = "temporary-staff"
    case trainingWording = "training-wording"

    public enum Group: Sendable { case always, important, ceo }

    public var group: Group {
        switch self {
        case .money, .leavingOffice, .mainBranch, .irreversible, .permissions, .outsideWorkspace, .licences, .rules,
            .officeItems, .projects, .privateFiles:
            .always
        case .bigGoal, .web, .permanentStaff, .planScope, .trainingRules, .unsure: .important
        case .plan, .replan, .question, .meeting, .modelSize, .temporaryStaff, .trainingWording: .ceo
        }
    }

    public static func all(_ group: Group) -> [DecisionTopic] { allCases.filter { $0.group == group } }

    /// As Settings → Approvals lists it.
    public var title: String {
        switch self {
        case .money: "Spending money, or using extra usage"
        case .officeItems: "What stands in your office"
        case .leavingOffice: "Anything leaving the office: messages, posts, pushes, pull requests, deploys"
        case .mainBranch: "Merging into your main branch"
        case .projects: "Adding a project, what employees may do in it, and merging into it"
        case .privateFiles: "Reading a file HQ leaves out of your projects"
        case .irreversible: "Anything that can't be undone"
        case .permissions: "Secrets, sign-ins and what an employee is allowed to do"
        case .outsideWorkspace: "Working outside the workspace, or in a new folder"
        case .licences: "Anything whose licence isn't clear"
        case .rules: "HQ's own rules and these lists"
        case .bigGoal: "Starting a goal that needs a lot of usage"
        case .web: "Reading the web for a goal"
        case .permanentStaff: "Hiring a permanent employee, or letting one go"
        case .planScope: "Dropping something you asked for, or changing what \u{201C}done\u{201D} means"
        case .trainingRules: "Training changes about permissions or guardrails"
        case .unsure: "What the CEO is unsure about"
        case .plan: "Plans: who does what, in which order"
        case .replan: "Changing a plan, and trying again"
        case .question: "Employees' questions about wording, approach and small scope"
        case .meeting: "What a decision meeting ends in"
        case .modelSize: "A bigger or smaller model for a task, or Claude Code when another brain is used up"
        case .temporaryStaff: "Hiring temporary copies and letting them go"
        case .trainingWording: "Training changes to wording and skills"
        }
    }
}

/// The owner's settings for who decides, as stored.
public struct DecisionRights: Sendable, Equatable, Codable {
    /// "Next time ask me", from a decision the owner would have liked to make.
    public struct AskMe: Sendable, Equatable, Codable, Identifiable {
        public var topic: DecisionTopic
        /// The question it came from; nil means the whole topic.
        public var about: String?

        public init(topic: DecisionTopic, about: String? = nil) {
            self.topic = topic
            self.about = about
        }

        public var id: String { "\(topic.rawValue):\(about ?? "")" }
    }

    public static let firstThreshold = 1_000_000

    public private(set) var handedOver: Set<DecisionTopic> = []
    public private(set) var askMe: [AskMe] = []
    /// A goal estimated to take more tokens than this is the owner's to start.
    public var usageThreshold = Self.firstThreshold

    public init() {}

    enum CodingKeys: String, CodingKey { case handedOver, askMe, usageThreshold }

    /// Whatever the stored text says, only important topics can be handed over.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let topics = try values.decodeIfPresent([String].self, forKey: .handedOver) ?? []
        for topic in topics.compactMap(DecisionTopic.init(rawValue:)) { hand(topic, toCEO: true) }
        for rule in try values.decodeIfPresent([AskMe].self, forKey: .askMe) ?? [] { ask(rule) }
        usageThreshold = try values.decodeIfPresent(Int.self, forKey: .usageThreshold) ?? Self.firstThreshold
    }

    /// Does nothing for a topic that is always the owner's.
    public mutating func hand(_ topic: DecisionTopic, toCEO: Bool) {
        guard topic.group == .important else { return }
        if toCEO { handedOver.insert(topic) } else { handedOver.remove(topic) }
    }

    /// Only employees' questions differ enough for a rule about one of them; the rest is asked by topic.
    public mutating func ask(_ rule: AskMe) {
        guard rule.topic.group == .ceo else { return hand(rule.topic, toCEO: false) }
        var rule = rule
        if rule.topic != .question && rule.topic != .meeting { rule.about = nil }
        guard !askMe.contains(rule) else { return }
        askMe.append(rule)
    }

    public mutating func stopAsking(_ rule: AskMe) { askMe.removeAll { $0 == rule } }

    /// Whether the CEO may decide this. `text` is the question, for the rules about one kind of question.
    public func ceoDecides(_ topic: DecisionTopic, about text: String = "") -> Bool {
        switch topic.group {
        case .always: false
        case .important: handedOver.contains(topic)
        case .ceo:
            !askMe.contains { rule in
                rule.topic == topic && rule.about.map { Self.alike($0, text) } ?? true
            }
        }
    }

    /// Half of the shorter question's longer words are in the other one too.
    static func alike(_ left: String, _ right: String) -> Bool {
        let (left, right) = (words(left), words(right))
        let shorter = min(left.count, right.count)
        return shorter > 0 && left.intersection(right).count * 2 >= shorter
    }

    private static let common: Set<String> = [
        "about", "could", "does", "from", "have", "should", "that", "their", "them", "then", "there", "these", "they",
        "this", "what", "when", "where", "which", "with", "would", "your",
    ]

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 4 })
            .subtracting(common)
    }
}
