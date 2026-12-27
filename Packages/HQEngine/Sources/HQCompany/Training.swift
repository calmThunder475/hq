import Foundation
import HQModel

/// Who trains tonight. Each permanent employee trains every so many nights; the longest wait goes first, and someone
/// whose tools changed goes before everyone.
public enum Rota {
    public static let standardDays = 15
    public static let allowedDays = 1...60

    public struct Person: Sendable, Equatable {
        public var id: String
        public var last: Night?
        /// Their tools got a new version.
        public var isHurried: Bool

        public init(id: String, last: Night? = nil, isHurried: Bool = false) {
            self.id = id
            self.last = last
            self.isHurried = isHurried
        }
    }

    /// How many train in one night, so that everyone has had a turn when the days are over.
    public static func group(of people: Int, every days: Int) -> Int {
        let days = min(max(days, allowedDays.lowerBound), allowedDays.upperBound)
        return (people + days - 1) / days
    }

    /// Everyone whose turn it is, first in line first. Whoever doesn't fit tonight stays in line, so a short or lost
    /// night moves the rota on and skips nobody.
    public static func line(_ people: [Person], on night: Night, every days: Int) -> [Person] {
        people.filter { person in person.isHurried || person.last.map { night - $0 >= days } ?? true }
            .sorted { left, right in
                if left.isHurried != right.isHurried { return left.isHurried }
                return (left.last?.day ?? .min, left.id) < (right.last?.day ?? .min, right.id)
            }
    }
}

/// Training may use a tenth of the week's usage (rolling seven days, tokens as the Usage page counts them).
public enum TrainingBudget {
    public static let share = 0.1
    /// What a session is taken to need before there are any to go by.
    public static let firstGuess = 40_000

    public static func covers(week: Int, trained: Int, session: Int) -> Bool {
        Double(trained + session) <= share * Double(week)
    }
}

/// The badge on the Staff window, from the last five drill scores.
public enum Level: String, Sendable, CaseIterable {
    case new = "New"
    case junior = "Junior"
    case mid = "Mid"
    case senior = "Senior"

    static let counted = 5
    static let needed = 3

    /// `scores` oldest first.
    public init(_ scores: [Double]) {
        guard scores.count >= Self.needed else {
            self = .new
            return
        }
        let last = scores.suffix(Self.counted)
        let mean = last.reduce(0, +) / Double(last.count)
        self = mean < 6 ? .junior : mean < 8 ? .mid : .senior
    }
}
