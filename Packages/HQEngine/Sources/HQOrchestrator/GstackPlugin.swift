import Foundation
import HQModel

/// HQ's own view of the installed gstack (spike S4): `<scratch>/gstack-plugin/<version>/` with a plugin manifest
/// and `skills/<name>` links into the install, and a gstack home per project with HQ's settings (spike S1). The
/// owner's gstack install and `~/.gstack` are never written.
public struct GstackPlugin: Sendable, Equatable {
    public var install: GstackInstall
    public var folder: URL

    /// Builds the plugin folder for this version once; a new gstack version gets a new folder.
    public static func build(_ install: GstackInstall, scratch: URL) throws -> GstackPlugin {
        let files = FileManager.default
        let safeVersion = install.version.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        let folder = scratch.appending(path: "gstack-plugin/\(safeVersion)", directoryHint: .isDirectory)
        let skills = folder.appending(path: "skills", directoryHint: .isDirectory)
        let manifest = folder.appending(path: ".claude-plugin/plugin.json")
        try files.createDirectory(at: skills, withIntermediateDirectories: true)
        try files.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let body: [String: String] = [
            "name": SkillMap.plugin, "version": install.version,
            "description": "HQ's read-only view of the installed gstack skills its phases use",
        ]
        let data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .prettyPrinted])
        try data.write(to: manifest, options: .atomic)
        for name in SkillMap.all.sorted() {
            guard let source = install.skills[name] else { continue }
            let link = skills.appending(path: name)
            if (try? files.destinationOfSymbolicLink(atPath: link.path)) == source.path { continue }
            try? files.removeItem(at: link)
            try files.createSymbolicLink(at: link, withDestinationURL: source)
        }
        return GstackPlugin(install: install, folder: folder)
    }

    /// The project's gstack home, made and seeded on first use: no update checks, telemetry, sync, upgrades or
    /// proactive suggestions, and the onboarding already done, so a run never stops to ask.
    public static func home(project: String, scratch: URL) throws -> URL {
        let safe = project.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        let home = scratch.appending(path: "projects/\(safe.isEmpty ? "default" : safe)/gstack-home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let config = home.appending(path: "config.yaml")
        if !FileManager.default.fileExists(atPath: config.path) {
            try """
            update_check: false
            telemetry: off
            artifacts_sync_mode: off
            auto_upgrade: false
            proactive: off
            """.write(to: config, atomically: true, encoding: .utf8)
        }
        for marker in markers {
            let file = home.appending(path: marker)
            if !FileManager.default.fileExists(atPath: file.path) {
                FileManager.default.createFile(atPath: file.path, contents: Data())
            }
        }
        return home
    }

    /// gstack's one-time prompts, marked as answered (from the owner's `~/.gstack` at gstack 1.113).
    static let markers = [
        ".activated", ".telemetry-prompted", ".proactive-prompted", ".welcome-seen", ".completeness-intro-seen",
        ".first-loop-tip-shown", ".feature-prompted-model-overlay", ".plan-tune-hooks-prompted",
        ".hooks-on-by-default-notice", ".skill-contracts-default-off-notice",
    ]
}
