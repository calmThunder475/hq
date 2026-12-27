import Foundation

/// One night, named by the day its shift began: 24 December covers the hours after midnight too, when the shift began in
/// the evening.
public struct Night: Sendable, Hashable, Comparable, Codable, CustomStringConvertible {
    /// Days since 1 January 1970, in the owner's calendar.
    public let day: Int

    public init(day: Int) { self.day = day }

    public init(_ date: Date, _ calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        day = Self.utc.date(from: parts).map { Int($0.timeIntervalSince1970 / 86400) } ?? 0
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// "2026-12-24".
    public var description: String {
        let parts = Self.utc.dateComponents(
            [.year, .month, .day], from: Date(timeIntervalSince1970: Double(day) * 86400))
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func < (left: Night, right: Night) -> Bool { left.day < right.day }
    public static func - (left: Night, right: Night) -> Int { left.day - right.day }

    public init(from decoder: any Decoder) throws { day = try decoder.singleValueContainer().decode(Int.self) }
    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(day)
    }
}

/// The hours the owner lets HQ work through queued goals and training. Off until the owner turns it on.
public struct NightShift: Sendable, Equatable, Codable {
    public var isOn = false
    /// Minutes after midnight.
    public var start = 60
    public var end = 7 * 60

    public init(isOn: Bool = false, start: Int = 60, end: Int = 7 * 60) {
        self.isOn = isOn
        self.start = start
        self.end = end
    }

    /// The night `date` is in, or nil outside the shift or when it is off.
    public func night(at date: Date, _ calendar: Calendar) -> Night? {
        guard isOn, start != end else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let now = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        if start < end { return (start..<end).contains(now) ? Night(date, calendar) : nil }
        if now >= start { return Night(date, calendar) }
        return now < end ? Night(day: Night(date, calendar).day - 1) : nil
    }
}
