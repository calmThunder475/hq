import CryptoKit
import Foundation
import HQCompany
import HQModel
import HQStore

extension Office {
    /// SHA-256 of the cards and handbooks an older HQ copied and has corrected since. A copy the owner never edited still has one
    /// of these, so it takes the correction; an edited card is always kept.
    static let supersededCards: Set<String> = [
        "fc0377997ae3fc0c6623650c73b41e840962d39efb7c32443be15efd4dff4547",  // technical-writer, M4
        "7979887cf008193d153db2d2dc1eba2efaf6dbcee1317e3d1161d49e11add4f2",  // intern, M4
        "99b6c3f4f9dc2951d69c871413bacb549f3960fd7afe6e293236b131d8164640",  // market-researcher, M4
        "337346ef2816649520e36c54766cb39164d84b19d77a2376a34c0ccf0ca7adb1",  // ceo, M4
        "3fbda8646055134e88a79f021589d9547e11b038908ee24a25b363b3c017a315",  // the handbook, M4
        "8071bdabe9a047bc12a71e4799178da151e619b258472f5d99048d371ffe0099",  // the handbook, M4 after the trial
    ]

    static func installCard(_ card: URL, at target: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: target.path) else { return try files.copyItem(at: card, to: target) }
        let hash = SHA256.hash(data: try Data(contentsOf: target)).map { String(format: "%02x", $0) }.joined()
        guard supersededCards.contains(hash) else { return }
        try Data(contentsOf: card).write(to: target, options: .atomic)
    }
}

extension Office {
    /// The bundled drills, beside the cards. A drill that is there already is left as it is.
    static func installDrills(from source: URL, paths: HQPaths) throws {
        let files = FileManager.default
        let bundled = source.appending(path: "Staff/drills", directoryHint: .isDirectory)
        let target = paths.dataRoot.appending(path: "Staff/drills", directoryHint: .isDirectory)
        guard let names = files.enumerator(atPath: bundled.path)?.compactMap({ $0 as? String }) else { return }
        for name in names where name.hasSuffix(".md") || name.hasSuffix(".yml") {
            let new = target.appending(path: name)
            guard !files.fileExists(atPath: new.path) else { continue }
            try files.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: bundled.appending(path: name), to: new)
        }
    }
}

/// Why an edited card wasn't saved, one line per field.
public struct CardProblem: Error, Sendable, Equatable {
    public let lines: [String]
}

/// The role cards and the handbook, as the owner edits them. Each save keeps the version before it beside the file.
extension Office {
    nonisolated public var staff: StaffLibrary { library.withLock { $0 } }

    nonisolated var handbookFile: URL { setup.paths.dataRoot.appending(path: "Company/handbook.md") }
    nonisolated func cardFile(_ role: String) -> URL {
        setup.paths.dataRoot.appending(path: "Staff/roles/\(role).md")
    }

    nonisolated public func cardText(_ role: String) throws -> String {
        try String(contentsOf: cardFile(role), encoding: .utf8)
    }

    /// What is wrong with a card as written; empty when it can be saved.
    nonisolated public func problems(in text: String, role: String) -> [String] {
        let known = Set(staff.cards.keys).union([role])
        switch RoleCardParser.parse(text, context: RoleCardContext(knownRoles: known)) {
        case .failure(let issues): return issues.issues.map(\.description)
        case .success(let card): return card.role == role ? [] : ["front matter.role: the role stays \(role)"]
        }
    }

    public func saveCard(_ role: String, _ text: String) async throws {
        let problems = problems(in: text, role: role)
        guard problems.isEmpty else { throw CardProblem(lines: problems) }
        try replace(cardFile(role), with: text)
        await reloadStaff()
    }

    nonisolated public var handbookText: String { (try? String(contentsOf: handbookFile, encoding: .utf8)) ?? "" }

    public func saveHandbook(_ text: String) async throws {
        try replace(handbookFile, with: text)
        await reloadStaff()
    }

    private func reloadStaff() async {
        let roles = setup.paths.dataRoot.appending(path: "Staff/roles", directoryHint: .isDirectory)
        let fresh = StaffLibrary.load(roles: roles, handbook: handbookFile)
        library.withLock { $0 = fresh }
        await orchestrator.setStaff(fresh)
    }

    private func replace(_ file: URL, with text: String) throws {
        let before = try? Data(contentsOf: file)
        let new = Data(text.utf8)
        guard before != new else { return }
        if let before {
            let folder = file.deletingLastPathComponent().appending(path: "earlier", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = Int(store.now().timeIntervalSince1970 * 1000)
            let name = file.deletingPathExtension().lastPathComponent
            try before.write(to: folder.appending(path: "\(name)-\(stamp).md"))
        }
        try new.write(to: file, options: .atomic)
    }
}
