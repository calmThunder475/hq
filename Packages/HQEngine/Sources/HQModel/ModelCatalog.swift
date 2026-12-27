import Foundation

/// How big a model a piece of work gets (owner change 7). HQ picks a tier; the CLI's own model list says which
/// model that is today.
public enum ModelTier: String, Sendable, Codable, CaseIterable, Comparable, CodingKeyRepresentable {
    case small, medium, large

    public var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: ModelTier, rhs: ModelTier) -> Bool { lhs.order < rhs.order }

    public var name: String { rawValue.capitalized }
    public var above: ModelTier? { self == .large ? nil : Self.allCases[order + 1] }
    public var below: ModelTier? { self == .small ? nil : Self.allCases[order - 1] }
}

/// `claude --effort`.
public enum Effort: String, Sendable, Codable, CaseIterable, Comparable {
    case low, medium, high, xhigh, max

    public var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    public static func < (lhs: Effort, rhs: Effort) -> Bool { lhs.order < rhs.order }
}

/// One entry of the CLI's model list, as its start-up handshake reports it.
public struct CLIModel: Sendable, Equatable, Codable, Identifiable {
    /// What `--model` takes: an alias (`sonnet`) or a full name.
    public var value: String
    public var resolvedModel: String?
    public var displayName: String?
    public var description: String?
    /// An older model the CLI lists under "more": offered in Settings, never picked by HQ itself.
    public var overflow: Bool?
    public var supportsEffort: Bool?
    public var supportedEffortLevels: [String]?

    public var id: String { value }
    public var name: String { displayName ?? value }

    public init(
        value: String, resolvedModel: String? = nil, displayName: String? = nil, description: String? = nil,
        overflow: Bool? = nil, supportsEffort: Bool? = nil, supportedEffortLevels: [String]? = nil
    ) {
        self.value = value
        self.resolvedModel = resolvedModel
        self.displayName = displayName
        self.description = description
        self.overflow = overflow
        self.supportsEffort = supportsEffort
        self.supportedEffortLevels = supportedEffortLevels
    }

    public var efforts: [Effort] {
        supportsEffort == true ? (supportedEffortLevels ?? []).compactMap(Effort.init(rawValue:)).sorted() : []
    }
}

/// The models a CLI offers, sorted into tiers. Nothing here names a version: the CLI's aliases and its own
/// descriptions decide, and the owner can change any of it in Settings → Models.
public struct ModelCatalog: Sendable, Equatable, Codable {
    public var cliVersion: String?
    public var models: [CLIModel]

    public init(cliVersion: String? = nil, models: [CLIModel]) {
        self.cliVersion = cliVersion
        self.models = models
    }

    /// Used only until a list has been read: the CLI's three long-standing aliases, with no effort levels.
    public static let aliases = ModelCatalog(models: ["haiku", "sonnet", "opus"].map { CLIModel(value: $0) })

    /// Reads the answer to the CLI's `initialize` control request. Only the model list and version are kept: the
    /// same answer names the owner's account.
    public static func parse(_ output: String) -> ModelCatalog? {
        for text in output.split(separator: "\n") {
            guard let line = try? JSONDecoder().decode(InitializeLine.self, from: Data(text.utf8)),
                let answer = line.response?.response, let models = answer.models, !models.isEmpty
            else { continue }
            return ModelCatalog(cliVersion: answer.claudeCodeVersion, models: models)
        }
        return nil
    }

    /// The choices the owner sees: everything but the "default" entry, which only repeats another one.
    public var choices: [CLIModel] { models.filter { $0.value != "default" } }

    public func model(_ value: String) -> CLIModel? {
        choices.first { $0.value == value } ?? choices.first { $0.resolvedModel == value }
    }

    public func name(_ value: String) -> String { model(value)?.name ?? value }

    /// The CLI's model families, by alias.
    static let families: [(String, ModelTier)] = [
        ("haiku", .small), ("sonnet", .medium), ("opus", .large), ("fable", .large),
    ]
    /// For an alias HQ has never seen: the words of its description.
    static let words: [(ModelTier, [String])] = [
        (.large, ["complex", "tough", "hardest", "most capable", "most powerful"]),
        (.medium, ["efficient", "balanced", "everyday", "simpler"]),
        (.small, ["fast", "quick", "lightweight", "smallest"]),
    ]

    /// The tier of an alias or model name; nil when nothing says (the owner sorts it in Settings).
    public func tier(of value: String) -> ModelTier? {
        if let tier = ModelTier(rawValue: value) { return tier }
        let entry = model(value)
        let names = [value, entry?.resolvedModel ?? ""].map { $0.lowercased() }
        if let family = Self.families.first(where: { family in names.contains { $0.contains(family.0) } }) {
            return family.1
        }
        let text = (entry?.description ?? "").lowercased()
        return Self.words.first { $0.1.contains { text.contains($0) } }?.0
    }

    /// The model HQ picks for a tier when the owner hasn't: the CLI's own default when it's in that tier, else
    /// the first current one listed. A tier with no model uses the next one up, then down.
    public func pick(_ tier: ModelTier) -> CLIModel? {
        let current = choices.filter { $0.overflow != true }
        let standard = models.first { $0.value == "default" }?.resolvedModel
        func best(_ tier: ModelTier) -> CLIModel? {
            let fitting = current.filter { self.tier(of: $0.value) == tier }
            return fitting.first { $0.resolvedModel != nil && $0.resolvedModel == standard } ?? fitting.first
        }
        let larger = ModelTier.allCases.filter { $0 > tier }
        let smaller = ModelTier.allCases.filter { $0 < tier }.reversed()
        return ([tier] + larger + smaller).lazy.compactMap(best).first
    }

    /// The highest effort the model takes up to `wanted`, or its lowest; nil when it takes none.
    public func effort(_ wanted: Effort, for value: String) -> Effort? {
        let levels = model(value)?.efforts ?? []
        return levels.last { $0 <= wanted } ?? levels.first
    }
}

/// The parts of the CLI's `initialize` answer HQ reads.
private struct InitializeLine: Decodable {
    var response: InitializeResponse?
}

private struct InitializeResponse: Decodable {
    var response: InitializeAnswer?
}

private struct InitializeAnswer: Decodable {
    var models: [CLIModel]?
    var claudeCodeVersion: String?

    enum CodingKeys: String, CodingKey {
        case models
        case claudeCodeVersion = "claude_code_version"
    }
}
