import Foundation
import HQCanary
import HQModel
import HQOrchestrator

/// One line of the first-launch readiness sheet: the `doctor` checks HQ can make from inside the app.
public struct ReadinessCheck: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case claude, signIn = "sign-in", brain, gstack, listener, canary, disk
    }

    public var kind: Kind
    public var passed: Bool
    /// What was found ("2.1.353 at /opt/homebrew/bin/claude") or what is wrong.
    public var detail: String
    /// The one thing to do about a failure, in words; nil when it passed.
    public var fix: String?

    public var id: Kind { kind }
    public var title: String {
        switch kind {
        case .claude: "Claude Code"
        case .signIn: "Claude sign-in"
        case .brain: "Main brain"
        case .gstack: "gstack"
        case .listener: "Safety hook listener"
        case .canary: "CLI self-test"
        case .disk: "Free disk space"
        }
    }
}

/// A full-width banner under the toolbar (DESIGN.md "Banners"): its code, one sentence, when it was last checked,
/// and one fix.
public struct Banner: Sendable, Equatable, Identifiable {
    public enum Fix: String, Sendable {
        case restartListener, runCanary, retryStore, findClaude, workAnyway, openBrains
    }

    public var code: String
    public var sentence: String
    public var checkedAt: Date
    public var fix: Fix
    /// True for a notice that doesn't pause new starts (an unrecorded CLI version that passed the canary).
    public var informational = false
    /// It pauses new starts, but nothing is wrong.
    public var isCalm = false

    public var id: String { code }

    /// The first sentence without its full stop: why work is paused, for a status line.
    public var reason: String {
        let first = sentence.range(of: ". ").map { String(sentence[..<$0.lowerBound]) } ?? sentence
        return first.hasSuffix(".") ? String(first.dropLast()) : first
    }

    public var fixTitle: String {
        switch fix {
        case .restartListener: "Restart listener"
        case .runCanary: "Run self-test"
        case .retryStore: "Retry"
        case .findClaude: "Find Claude Code"
        case .workAnyway: "Work anyway"
        case .openBrains: "Open Brains"
        }
    }
}

/// The checks that don't need a run: what `scripts/doctor` checks, minus the build tools.
public enum ReadinessProbe {
    /// Only `loggedIn` is read from `claude auth status --json`; the email, organisation and tokens are never
    /// read or stored (CLAUDE.md: HQ never reads the CLIs' sign-in tokens).
    public static func signedIn(_ statusJSON: String?) -> Bool {
        guard let data = statusJSON?.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return false }
        return object["loggedIn"] as? Bool == true
    }

    public static func gstackVersion(home: URL) -> String? {
        let file = home.appending(path: ".claude/skills/gstack/VERSION")
        return (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func freeGigabytes(at url: URL) -> Int? {
        var target = url
        while !FileManager.default.fileExists(atPath: target.path), target.pathComponents.count > 1 {
            target.deleteLastPathComponent()
        }
        let values = try? target.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage.map { Int($0 / 1_000_000_000) }
    }

    public static func canaryCheck(_ readiness: CLIReadiness) -> ReadinessCheck {
        switch readiness {
        case .recorded(let version):
            ReadinessCheck(kind: .canary, passed: true, detail: "Claude Code \(version) has recorded fixtures")
        case .tolerant(let version):
            ReadinessCheck(kind: .canary, passed: true, detail: "Claude Code \(version) passed the self-test")
        case .needsCanary(let version):
            ReadinessCheck(
                kind: .canary, passed: false, detail: "Claude Code \(version) is new to HQ",
                fix: "Run the self-test (\(CLICanary.expectedUse)).")
        case .failed(let version, let checks):
            ReadinessCheck(
                kind: .canary, passed: false,
                detail: "Claude Code \(version) failed: \(checks.map(\.rawValue).joined(separator: ", "))",
                fix: "Stay on the previous version (npm install -g @anthropic-ai/claude-code@<previous>), or wait.")
        case .missing:
            ReadinessCheck(
                kind: .canary, passed: false, detail: "no Claude Code to test", fix: "Install Claude Code first.")
        }
    }

    /// The banner a CLI state needs, if any.
    public static func banner(_ readiness: CLIReadiness, testsItself: Bool = false, at now: Date) -> Banner? {
        switch readiness {
        // A version that passed is no news: its readiness line says so.
        case .recorded, .tolerant: nil
        case .needsCanary(let version) where testsItself:
            Banner(
                code: "HQ-CANARY-006",
                sentence: "HQ is testing Claude Code \(version) before new work starts. It takes about a minute.",
                checkedAt: now, fix: .runCanary)
        case .needsCanary(let version):
            Banner(
                code: "HQ-CANARY-006",
                sentence: "Claude Code \(version) is new to HQ. New work waits until the self-test passes.",
                checkedAt: now, fix: .runCanary)
        case .failed(let version, let checks):
            Banner(
                code: "HQ-CANARY-004",
                sentence:
                    "Claude Code \(version) failed the self-test (\(checks.map(\.rawValue).joined(separator: ", "))). "
                    + "New work is paused; stay on the previous version or wait for the next update.",
                checkedAt: now, fix: .runCanary)
        case .missing:
            Banner(
                code: "HQ-CANARY-001", sentence: "HQ can't find Claude Code. New work is paused.", checkedAt: now,
                fix: .findClaude)
        }
    }
}

/// What HQ found when it looked: the inputs of the readiness sheet and the banners, gathered by `Office` (or a
/// test) so the rules below stay pure.
public struct ReadinessInputs: Sendable, Equatable {
    public var cli: URL?
    public var version: String?
    /// `claude auth status --json`, or nil when it couldn't run.
    public var authStatusJSON: String?
    public var gstackVersion: String?
    /// Nil while the listener runs; otherwise why it doesn't.
    public var listenerProblem: String?
    public var canary: CLIReadiness
    public var freeGigabytes: Int?
    /// HQ tests a new version without asking.
    public var testsItself = false

    public init(
        cli: URL?, version: String?, authStatusJSON: String?, gstackVersion: String?, listenerProblem: String?,
        canary: CLIReadiness, freeGigabytes: Int?
    ) {
        self.cli = cli
        self.version = version
        self.authStatusJSON = authStatusJSON
        self.gstackVersion = gstackVersion
        self.listenerProblem = listenerProblem
        self.canary = canary
        self.freeGigabytes = freeGigabytes
    }
}

/// The readiness sheet's lines and the banners, from what was found.
public enum Readiness {
    /// Below this, the disk line fails (worktrees, logs and backups need room). It never pauses starts by itself:
    /// the store banner does that when writes actually fail.
    public static let minimumFreeGigabytes = 5

    public static func checks(_ inputs: ReadinessInputs) -> [ReadinessCheck] {
        var checks: [ReadinessCheck] = []
        if let cli = inputs.cli {
            checks.append(
                ReadinessCheck(
                    kind: .claude, passed: inputs.version != nil,
                    detail: "\(inputs.version ?? "unknown version") at \(cli.path)",
                    fix: inputs.version == nil ? "Run \(cli.path) --version in Terminal to see what's wrong." : nil))
        } else {
            checks.append(
                ReadinessCheck(
                    kind: .claude, passed: false, detail: "not found on the login shell's PATH or the usual places",
                    fix: "Install Claude Code, or choose its path in Settings → Brains."))
        }
        let signedIn = ReadinessProbe.signedIn(inputs.authStatusJSON)
        checks.append(
            ReadinessCheck(
                kind: .signIn, passed: signedIn, detail: signedIn ? "signed in" : "not signed in",
                fix: signedIn ? nil : "Run claude in Terminal once and sign in with your subscription."))
        checks.append(
            ReadinessCheck(
                kind: .gstack, passed: inputs.gstackVersion != nil,
                detail: inputs.gstackVersion.map { "version \($0)" } ?? "not installed",
                fix: inputs.gstackVersion == nil
                    ? "Install gstack in ~/.claude/skills/gstack; employees use the written checklists until then."
                    : nil))
        checks.append(
            ReadinessCheck(
                kind: .listener, passed: inputs.listenerProblem == nil,
                detail: inputs.listenerProblem ?? "running on a private socket",
                fix: inputs.listenerProblem == nil ? nil : "Press Restart listener."))
        checks.append(ReadinessProbe.canaryCheck(inputs.canary))
        let free = inputs.freeGigabytes
        let roomy = free.map { $0 >= minimumFreeGigabytes } ?? false
        checks.append(
            ReadinessCheck(
                kind: .disk, passed: roomy, detail: free.map { "\($0) GB free" } ?? "couldn't read free space",
                fix: roomy ? nil : "Free at least \(minimumFreeGigabytes) GB on the disk holding ~/HQ."))
        return checks
    }

    /// Every banner the state needs, the ones that pause new starts first.
    public static func banners(_ inputs: ReadinessInputs, at now: Date) -> [Banner] {
        var banners: [Banner] = []
        if let problem = inputs.listenerProblem {
            banners.append(
                Banner(
                    code: "HQ-LISTENER-001",
                    sentence: "The safety hook listener is down (\(problem)). New work waits until it's back; "
                        + "running work that needs it is blocked.", checkedAt: now, fix: .restartListener))
        }
        if let canary = ReadinessProbe.banner(inputs.canary, testsItself: inputs.testsItself, at: now) {
            banners.append(canary)
        }
        return banners.sorted { !$0.informational && $1.informational }
    }

    static let claudeKinds: Set<ReadinessCheck.Kind> = [.claude, .signIn, .canary]
    static let brainCode = "HQ-BRAIN-001"

    /// The lines for these brains: Claude Code's own only when it is one of them, and the main one's when that is another.
    static func fitted(_ checks: [ReadinessCheck], to brains: BrainDesk) -> [ReadinessCheck] {
        var fitted = checks.filter { brains.settings.isOn(.claudeCode) || !claudeKinds.contains($0.kind) }
        guard brains.main != .claudeCode else { return fitted }
        let works = brains.works(brains.main)
        fitted.insert(
            ReadinessCheck(
                kind: .brain, passed: works, detail: "\(brains.main.title) is \(works ? "ready" : "not ready")",
                fix: works ? nil : "Finish it in Settings → Models → Brains."), at: 0)
        return fitted
    }

    /// Trouble with Claude Code pauses nothing when it isn't on, or when another brain leads.
    static func fitted(_ banners: [Banner], to brains: BrainDesk, busy: Bool, at now: Date) -> [Banner] {
        guard brains.main != .claudeCode else { return banners }
        var fitted = banners.compactMap { banner -> Banner? in
            guard banner.code.hasPrefix("HQ-CANARY") else { return banner }
            var quiet = banner
            quiet.informational = true
            return brains.settings.isOn(.claudeCode) ? quiet : nil
        }
        if !brains.canLead {
            var banner = Banner(
                code: brainCode,
                sentence: busy
                    ? "HQ is getting \(brains.main.title) ready. New work waits until then."
                    : "\(brains.main.title), your main brain, isn't ready. New work is paused.", checkedAt: now,
                fix: .openBrains)
            banner.isCalm = busy
            fitted.insert(banner, at: 0)
        }
        return fitted
    }

    /// Why new starts pause, if any banner pauses them: the first such banner's code and sentence.
    public static func pauseReason(_ banners: [Banner]) -> String? {
        banners.first { !$0.informational }.map { "\($0.code): \($0.sentence)" }
    }

    /// The demo goal costs no quota, so the sheet offers it even when Claude Code isn't ready.
    public static func canRunRealWork(_ checks: [ReadinessCheck]) -> Bool {
        checks.filter { [.claude, .signIn, .brain, .listener, .canary].contains($0.kind) }.allSatisfy(\.passed)
    }
}
