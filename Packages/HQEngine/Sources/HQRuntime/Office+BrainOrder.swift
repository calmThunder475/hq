import HQModel
import HQOrchestrator

/// The order of the brains (owner change 20): the main one, then who takes over when its plan is used up.
extension Office {
    /// Claude Code has HQ's own checks: this only puts them in a row like the others'.
    var claudeLine: BrainLine {
        var line = BrainLine(.claudeCode, .ready)
        (line.path, line.version) = (cliPath?.path, cliPath.flatMap { _ in claudeVersion })
        func isMissing(_ kind: ReadinessCheck.Kind) -> Bool { claudeChecks.contains { $0.kind == kind && !$0.passed } }
        if !brains.settings.isOn(.claudeCode) {
            line.state = .off
        } else if let working = brainStates[.claudeCode],
            working.isBusy || (isMissing(.claude) && !working.said.isEmpty)
        {
            (line.state, line.said) = (working.state, working.said)
        } else if isMissing(.claude) {
            line.state = .notInstalled
        } else if isMissing(.signIn) {
            line.state = .notSignedIn
        } else if canaryRunning {
            line.state = .testing
        } else if let test = claudeChecks.first(where: { $0.kind == .canary && !$0.passed }) {
            line.state = .failed("\(test.detail).", fix: .test)
        }
        return line
    }

    private var claudeVersion: String? {
        claudeChecks.first { $0.kind == .claude && $0.passed }?.detail.components(separatedBy: " ").first
    }

    // MARK: The order

    /// The owner's order, the main brain first. What is left out is off, and stays signed in at its own program.
    public func setBrainOrder(_ order: [Brain]) async throws {
        try brains.change { $0.put(order) }
        for brain in Brain.others where !brains.settings.isOn(brain) {
            cli.others.withLock { $0[brain] = nil }
            guard let work = brainWork[brain] else { continue }
            work.cancel()
            await work.value
        }
        lookAtBrains()
        await settlePause()
    }

    /// First launch: "Your brains" is answered.
    public func finishBrainStep() throws { try brains.change { $0.asked = true } }
    nonisolated public var asksAboutBrains: Bool { !brains.settings.asked }
    nonisolated public var brainSettings: BrainSettings { brains.settings }

    /// Off in HQ, and still signed in at its own program: the owner may use it elsewhere. Signing out is its own button.
    public func turnOff(_ brain: Brain) async throws {
        try await setBrainOrder(brains.settings.order.filter { $0 != brain })
    }

    public func useLocalModel(_ name: String) throws {
        try brains.change { $0.localModel = name }
        look(at: .local)
    }
}
