import Foundation

/// How Codex and Gemini say that the owner's plan is used up: in the words of an error, not as an event of its own.
public enum PlanLimit {
    private static let words = [
        "hit your usage limit", "usage limit has been reached", "terminalquotaerror", "exhausted your capacity",
        "exhausted your daily quota", "quota exceeded",
    ]

    /// A limit event when the error is about the plan, else nothing. Its `kind` keeps when to try again, as written.
    static func events(_ problem: String) -> [AgentEvent] {
        let text = problem.lowercased()
        guard words.contains(where: text.contains) else { return [] }
        let when = text.range(of: "try again at ").map { "plan until " + text[$0.upperBound...] } ?? "plan"
        return [.rateLimit(RateLimit(status: "rejected", resetsAt: nil, kind: when, utilization: 1))]
    }

    /// Codex writes "3:45 PM" for today and "Dec 28th, 2026 3:45 PM" for another day, in local time.
    public static func reset(in kind: String?, after now: Date, calendar: Calendar = .current) -> Date? {
        guard let kind, let start = kind.range(of: "plan until ") else { return nil }
        let text = kind[start.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: ". \n"))
            .replacingOccurrences(of: "(\\d)(st|nd|rd|th),", with: "$1,", options: .regularExpression)
        let reader = DateFormatter()
        (reader.locale, reader.timeZone) = (Locale(identifier: "en_US_POSIX"), calendar.timeZone)
        reader.dateFormat = "MMM d, yyyy h:mm a"
        if let date = reader.date(from: text) { return date > now ? date : nil }
        reader.dateFormat = "h:mm a"
        guard let time = reader.date(from: text) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
    }
}
