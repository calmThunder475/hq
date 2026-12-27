import Foundation

/// The `hq-training` block a trainee ends with. HQ writes the notes; a proposal waits for the owner.
public struct HQTraining: Sendable, Equatable, Codable {
    public struct Proposal: Sendable, Equatable, Codable {
        /// `card` or `handbook`.
        public var target: String
        public var before: String
        public var after: String
        public var why: String
    }

    /// The whole tidied list; nil leaves the notes alone.
    public var notes: [String]?
    public var learned: [String]
    public var proposals: [Proposal]

    enum CodingKeys: String, CodingKey { case notes, learned, proposals }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        notes = try values.decodeIfPresent([String].self, forKey: .notes)
        learned = try values.decodeIfPresent([String].self, forKey: .learned) ?? []
        proposals = try values.decodeIfPresent([Proposal].self, forKey: .proposals) ?? []
    }

    public static func find(in text: String) -> HQTraining? { FencedBlock.last("hq-training", in: text) }
}

/// The lead's `hq-scores` block.
public struct HQScores: Sendable, Equatable, Codable {
    public struct Score: Sendable, Equatable, Codable {
        public var drill: String
        public var score: Double
        public var why: String
    }
    public var scores: [Score]

    public static func find(in text: String) -> HQScores? { FencedBlock.last("hq-scores", in: text) }
}

/// The lead's `hq-drill` block: a new drill for a change the owner approved.
public struct HQDrill: Sendable, Equatable, Codable {
    public var title: String
    public var task: String
    public var fixture: String
    public var rubric: String

    public static func find(in text: String) -> HQDrill? { FencedBlock.last("hq-drill", in: text) }
}

extension FencedBlock {
    /// The last block of that name that parses.
    static func last<Value: Decodable>(_ name: String, in text: String) -> Value? {
        bodies(name, in: text).reversed().lazy
            .compactMap { try? JSONDecoder().decode(Value.self, from: Data($0.utf8)) }.first
    }
}
