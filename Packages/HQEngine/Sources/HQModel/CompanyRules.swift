import Foundation

/// The rules for business roles that HQ checks itself, besides what their cards say (owner changes, part 0).
public enum CompanyRules {
    /// These work only on what the owner gave the goal: no web tools, and no network for their commands.
    public static let offlineRoles: Set<String> = ["financial-analyst", "data-analyst", "data-engineer"]

    /// Departments whose work the Tech lead reviews.
    public static let technical: Set<Department> = [.engineering, .data]

    /// The line each of these roles starts every document with.
    public static let drafts = ["legal-assistant": "lawyer", "financial-analyst": "accountant"]
    public static func draftLine(_ expert: String) -> String {
        "Draft. Check with a qualified \(expert) before using it."
    }

    /// Whether a document starts with its role's line. Headings, quotes and tags around it don't matter.
    public static func startsAsDraft(_ text: String, role: String) -> Bool {
        guard let expert = drafts[role] else { return true }
        let plain = text.replacingOccurrences(
            of: "<(style|script|head)[^>]*>[\\s\\S]*?</\\1>|<[^>]*>", with: " ", options: .regularExpression)
        let words = plain.lowercased().split { !$0.isLetter }.prefix(12).joined(separator: " ")
        return words.hasPrefix("draft check with a qualified") && words.contains(expert)
    }

    private static let email = "[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*\\.[A-Za-z]{2,}"
    /// With a country code, or an area code and two more groups, so that dates and prices aren't phone numbers.
    private static let phone =
        "(?<![\\w.])(\\+\\d[\\d ().-]{7,16}\\d|\\(\\d{2,5}\\)[ ]?\\d{3,4}[ -]?\\d{3,4}"
        + "|0\\d{2,4}[ -]\\d{3,4}[ -]\\d{3,4}|\\d{3}[ .-]\\d{3}[ .-]\\d{4})(?!\\w)"

    /// Email addresses and phone numbers in `text`, without the made-up ones reserved for examples.
    public static func contacts(in text: String) -> [String] {
        let addresses = matches(email, in: text).filter {
            let domain = $0.lowercased().split(separator: "@").last.map(String.init) ?? ""
            return !["example.com", "example.org", "example.net"].contains {
                domain == $0 || domain.hasSuffix("." + $0)
            }
                && !domain.hasSuffix(".example") && !domain.hasSuffix(".test")
        }
        let numbers = matches(phone, in: text).filter { !digits($0).contains("55501") }
        var seen: Set<String> = []
        return (addresses + numbers).filter { seen.insert($0.lowercased()).inserted }
    }

    /// The contacts in a sales or marketing document that aren't in anything the owner supplied.
    public static func unknownContacts(in text: String, supplied: String) -> [String] {
        let known = supplied.lowercased(), numbers = digits(supplied)
        return contacts(in: text).filter {
            $0.contains("@") ? !known.contains($0.lowercased()) : !numbers.contains(digits($0))
        }
    }

    private static func digits(_ text: String) -> String { text.filter(\.isNumber) }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]) }
        }
    }
}

extension StaffLibrary {
    /// Who reviews a build task: the Tech lead for technical work, otherwise a second employee of the same department,
    /// its lead first.
    public func reviewer(of role: String) -> String {
        guard let card = cards[role], !CompanyRules.technical.contains(card.department) else { return "tech-lead" }
        if card.lead != role, cards[card.lead]?.department == card.department { return card.lead }
        let colleagues = cards.values.filter { $0.department == card.department && $0.role != role }.map(\.role)
        return colleagues.min() ?? "tech-lead"
    }
}
