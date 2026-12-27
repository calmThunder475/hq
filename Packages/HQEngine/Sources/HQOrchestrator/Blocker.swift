import Foundation
import HQAdapters

/// Why a task can't be finished (trial finding 19). A bigger model helps only with `hard`; for the others the plan
/// has to change.
enum Blocker: String, Sendable, Equatable, Codable {
    case hard
    /// The role may not do something the task needs: the web, a folder, a command.
    case permissions
    /// Something the task was to work from isn't there.
    case inputs

    var needsNewPlan: Bool { self != .hard }

    private static let permissionWords = [
        "\\b(no|without|lacks?|have|needs?) (any )?([\\w-]+ (or|and) )?(web|internet|network|write|file|folder) access",
        "\\bpermission(s| settings?)?\\b", "\\bnot allowed to\\b",
        "\\b(sav(e|ing)|writ(e|es|ing)|edit(s|ing)?)\\b.{0,60}\\b(refused|denied|blocked)\\b",
        "\\b(refused|denied|blocked)\\b.{0,60}\\b(sav(e|ing)|writ(e|es|ing)|edit(s|ing)?)\\b",
    ]
    private static let things =
        "(research|findings?|facts?|sources?|inputs?|briefs?|documents?|notes|files?|specs?|"
        + "[\\w/-]+\\.(md|txt|csv|json))"
    private static let inputWords = [
        "\\bmissing\\b.{0,30}\\b\(things)\\b",
        "\\b\(things)\\b.{0,60}\\b(is|are|was|were) (still )?(missing|empty)\\b",
        "\\b\(things)\\b.{0,60}\\b(never|didn't|did not|hasn't|haven't) (reach|arrive|been)",
        "\\b\(things)\\b.{0,60}\\b(doesn't|don't|does not|do not) exist\\b",
        "\\bno (sourced |usable )?\(things)\\b.{0,40}\\b(in|to|from|here|exist)\\b",
        "\\b(needs?|waiting for|without) (the |any )?[\\w']+'?s? \(things)\\b",
    ]

    /// From the employee's own words, when it didn't say which it is.
    static func classify(_ text: String) -> Blocker {
        let words = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        func says(_ patterns: [String]) -> Bool {
            patterns.contains { words.range(of: $0, options: .regularExpression) != nil }
        }
        if says(inputWords) { return .inputs }
        return says(permissionWords) ? .permissions : .hard
    }
}

/// An employee's ```hq-beyond block.
struct BeyondBlock: Decodable, Equatable {
    var reason: String
    /// `hard`, `permissions` or `inputs`.
    var cause: String?
    /// What would fix it, in the employee's words.
    var suggestion: String?

    /// Words that name something missing win over "hard": the trial's writer kept being handed bigger models.
    var blocker: Blocker {
        let said = cause.flatMap(Blocker.init(rawValue:))
        return said == nil || said == .hard ? Blocker.classify(reason) : said ?? .hard
    }

    static func find(in text: String) -> BeyondBlock? {
        FencedBlock.bodies("hq-beyond", in: text).reversed().lazy.compactMap {
            try? JSONDecoder().decode(BeyondBlock.self, from: Data($0.utf8))
        }.first
    }
}
