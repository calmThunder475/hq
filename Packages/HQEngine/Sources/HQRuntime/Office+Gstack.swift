import Foundation
import GRDB
import HQCanary
import HQCompany
import HQModel
import HQOrchestrator
import HQStore

/// How HQ looks for a newer gstack and, only after the owner's yes, upgrades it. Tests replace both.
public struct GstackUpdates: Sendable {
    /// The latest release's version. It reads one public file and sends nothing about the owner.
    public var latest: @Sendable () -> String? = {
        Command.output("/usr/bin/curl", ["-sf", "--max-time", "8", address]).flatMap { text in
            let version = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return version.range(of: "^[0-9]+(\\.[0-9]+){1,4}$", options: .regularExpression) == nil ? nil : version
        }
    }
    /// Upgrades the install in that folder the way gstack does it; the reason when it couldn't.
    public var upgrade: @Sendable (URL) -> String? = { folder in
        func git(_ words: [String]) -> String? { Command.run("/usr/bin/git", words, timeout: 120, directory: folder) }
        guard let changes = git(["status", "--porcelain"]) else { return "its folder isn't a git checkout" }
        guard changes.isEmpty else { return "its folder has changes of your own" }
        guard git(["pull", "--ff-only", "--quiet"]) != nil else { return "git couldn't fast-forward it" }
        let setup = folder.appending(path: "setup").path
        return Command.run(setup, ["--refresh-registered", "--quiet"], timeout: 600, directory: folder) == nil
            ? "its setup didn't finish" : nil
    }

    static let address = "https://raw.githubusercontent.com/garrytan/gstack/main/VERSION"

    public init() {}

    static func isNewer(_ new: String, than old: String) -> Bool {
        new.compare(old, options: .numeric) == .orderedDescending
    }
}

extension Office {
    static let gstackKind = "gstack"
    static let gstackCheckedKey = "gstack.checked"
    static let upgrade = "Upgrade gstack"

    private var gstackFolder: URL { setup.home.appending(path: ".claude/skills/gstack", directoryHint: .isDirectory) }

    /// Once a week: is there a newer gstack? One card per version, and "Not now" is the last word on that version.
    func checkGstack() async throws {
        // A test's or a trial's own data folder: it never goes to the network.
        guard setup.environment["HQ_DATA_ROOT"] == nil,
            let have = ReadinessProbe.gstackVersion(home: setup.home)
        else { return }
        let now = store.now()
        let last = try store.setting(Date.self, Self.gstackCheckedKey)
        guard last.map({ now.timeIntervalSince($0) >= 7 * 24 * 3600 }) ?? true else { return }
        try store.setSetting(now, Self.gstackCheckedKey)
        let latest = setup.gstack.latest
        guard let new = await Task.detached(operation: { latest() }).value, GstackUpdates.isNewer(new, than: have)
        else { return }
        let id = "q-office-gstack-\(new)"
        let options = JSONValue.array([
            .object(["label": .string(Self.upgrade)]), .object(["label": .string("Not now")]),
        ])
        let card = QuestionRecord(
            id: id, sessionId: "", goalId: CapAdvice.goal, taskId: "gstack",
            question: "gstack \(new) is out, and you have \(have). Employees use its skills to plan, review and test. "
                + "Upgrading changes ~/.claude/skills/gstack, so your own Claude Code gets the new version too.",
            optionsJson: options.encodedString, recommended: nil, kind: Self.gstackKind, createdAt: now)
        try store.write { db in
            guard try QuestionRecord.fetchOne(db, key: id) == nil else { return }
            try db.execute(
                sql: "UPDATE questions SET state = 'closed', answered_at = ? WHERE kind = ? AND state = 'pending'",
                arguments: [now, Self.gstackKind])
            try card.insert(db)
        }
    }

    /// The owner said yes on the card.
    func upgradeGstack() async {
        let (folder, upgrade) = (gstackFolder, setup.gstack.upgrade)
        gstackNotice = OwnerNotice(id: "gstack", text: "HQ is upgrading gstack. This can take a few minutes.")
        let problem = await Task.detached { upgrade(folder) }.value
        let plugin = GstackInstall.scan(folder).flatMap { try? GstackPlugin.build($0, scratch: setup.paths.scratch) }
        await orchestrator.setGstack(plugin)
        await refresh()
        let version = plugin?.install.version ?? "?"
        let text =
            problem.map { "gstack wasn't upgraded: \($0). Run /gstack-upgrade in Claude Code to see why." }
            ?? "gstack is now \(version). Everyone who uses it trains on the next nights."
        gstackNotice = OwnerNotice(id: "gstack-\(version)", text: text)
    }

    public func dismissGstackNotice() { gstackNotice = nil }
}
