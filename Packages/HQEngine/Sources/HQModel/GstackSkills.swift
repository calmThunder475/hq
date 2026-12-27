import Foundation

/// The installed gstack: its version and every skill it ships, by the `name:` in each `SKILL.md`
/// (folder names and skill names can differ: `ship/` is `gstack-ship`).
public struct GstackInstall: Sendable, Equatable {
    public var root: URL
    public var version: String
    /// Skill name → its folder.
    public var skills: [String: URL]

    public init(root: URL, version: String, skills: [String: URL]) {
        self.root = root
        self.version = version
        self.skills = skills
    }

    /// Reads `<root>/VERSION` and `<root>/*/SKILL.md`; nil when there's no VERSION file.
    public static func scan(_ root: URL) -> GstackInstall? {
        guard
            let version = try? String(contentsOf: root.appending(path: "VERSION"), encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty
        else { return nil }
        var skills: [String: URL] = [:]
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            guard let text = try? String(contentsOf: folder.appending(path: "SKILL.md"), encoding: .utf8),
                text.hasPrefix("---")
            else { continue }
            let name = text.split(separator: "\n").dropFirst().prefix { $0 != "---" }
                .first { $0.hasPrefix("name:") }
                .map { $0.dropFirst(5).trimmingCharacters(in: .whitespaces) }
            if let name, !name.isEmpty { skills[name] = folder }
        }
        return GstackInstall(root: root, version: version, skills: skills)
    }
}

/// Which gstack skills each phase uses (the phase table, brief §3), and what an installed gstack offers of them.
public enum SkillMap {
    /// The plugin name HQ loads them under: a skill runs as `/hq-gstack:<name>` (spike S4).
    public static let plugin = "hq-gstack"

    /// Each phase's skills, in the order they run. Ship has none on purpose: `/gstack-ship` pushes and opens pull
    /// requests, so HQ ships itself (the goal branch and the Report), and `/land-and-deploy` and `/setup-deploy`
    /// are never loaded.
    public static let phases: [Phase: [String]] = [
        .think: ["office-hours"],
        .plan: ["autoplan", "plan-ceo-review", "plan-eng-review", "plan-design-review", "plan-devex-review"],
        .design: ["design-consultation", "design-shotgun", "design-html"],
        .build: ["careful"],
        .review: ["review"],
        .test: ["qa", "build-check", "test-audit"],
        .ship: [],
        .reflect: ["retro"],
    ]

    /// Skills HQ never loads, whatever a card or a later map asks for.
    public static let forbidden: Set<String> = ["gstack-ship", "ship", "land-and-deploy", "setup-deploy"]

    /// Every skill the plugin folder may hold.
    public static var all: Set<String> { Set(phases.values.joined()).subtracting(forbidden) }

    /// The skills a run in this phase gets: the phase's, that the card lists and gstack has installed.
    public static func skills(for phase: Phase, card: RoleCard?, install: GstackInstall?) -> [String] {
        let wanted = (phases[phase] ?? []).filter { card?.skills.contains($0) ?? false }
        return wanted.filter { install?.skills[$0] != nil && !forbidden.contains($0) }
    }

    /// The card's skills for this phase that gstack lacks: those steps use the card's fallback checklist.
    public static func missing(for phase: Phase, card: RoleCard?, install: GstackInstall?) -> [String] {
        let wanted = (phases[phase] ?? []).filter { card?.skills.contains($0) ?? false }
        return wanted.filter { install?.skills[$0] == nil }
    }
}
