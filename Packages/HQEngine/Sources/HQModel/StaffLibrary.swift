import Foundation

/// The role cards in a `roles` folder and the handbook beside them (`Staff/roles/*.md`, `Company/handbook.md`).
/// A card that doesn't validate is left out and listed in `problems`, so one bad edit never stops the office.
public struct StaffLibrary: Sendable, Equatable {
    public var cards: [String: RoleCard]
    public var handbook: String
    /// The file name and its issues, for every card left out.
    public var problems: [String: String]

    public init(cards: [String: RoleCard] = [:], handbook: String = "", problems: [String: String] = [:]) {
        self.cards = cards
        self.handbook = handbook
        self.problems = problems
    }

    public static func load(roles: URL, handbook: URL?, context: RoleCardContext = RoleCardContext()) -> StaffLibrary {
        var library = StaffLibrary()
        library.handbook = handbook.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let files = (try? FileManager.default.contentsOfDirectory(at: roles, includingPropertiesForKeys: nil)) ?? []
        for file in files.filter({ $0.pathExtension == "md" }).sorted(by: { $0.path < $1.path }) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                library.problems[file.lastPathComponent] = "couldn't be read"
                continue
            }
            switch RoleCardParser.parse(text, context: context) {
            case .success(let card):
                if card.role + ".md" != file.lastPathComponent {
                    library.problems[file.lastPathComponent] = "the file name must be \(card.role).md"
                } else {
                    library.cards[card.role] = card
                }
            case .failure(let issues):
                library.problems[file.lastPathComponent] = issues.issues.map(\.description).joined(separator: "; ")
            }
        }
        return library
    }

    /// What a run of this role is told before its task: the handbook, then the card's body.
    public func systemPrompt(for role: String) -> String? {
        guard let card = cards[role] else { return nil }
        return [handbook, "# Your role: \(card.name)\n\n" + card.body].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}
