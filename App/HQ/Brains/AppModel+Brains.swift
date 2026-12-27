import AppKit
import HQCanary
import HQModel
import HQRuntime

/// What is asked before a brain is turned on, and before anything is installed.
enum BrainSheet: Identifiable, Equatable {
    case turnOn(Brain)
    case install(Brain)

    var id: String {
        switch self {
        case .turnOn(let brain): "on-\(brain.rawValue)"
        case .install(let brain): "install-\(brain.rawValue)"
        }
    }
}

/// The two halves of "Your brains".
enum BrainStep { case main, order }

/// The owner's actions on the brains (owner changes 19 and 20).
extension AppModel {
    /// The one button of a row, by where the brain stands.
    func press(_ line: BrainLine) {
        let brain = line.brain
        switch line.state {
        case .off: if brain == .claudeCode { turnOn(brain) } else { brainSheet = .turnOn(brain) }
        case .notInstalled: brainSheet = .install(brain)
        case .notSignedIn: act("The sign-in didn't start") { await $0.signIn(brain) }
        case .ready: leave(brain)
        case .failed(_, let fix): mend(brain, fix)
        case .installing, .signingIn, .testing: act("It is still running") { await $0.cancelBrainWork(brain) }
        }
    }

    private func mend(_ brain: Brain, _ fix: BrainLine.Fix) {
        switch fix {
        case .install: brainSheet = .install(brain)
        case .signOut: leave(brain)
        case .test: if brain == .claudeCode { runCanary() } else { checkBrain(brain) }
        case .getNode: open(BrainInstall.nodeLink)
        case .getHomebrew: open(BrainInstall.brewLink)
        case .getRunner: open(BrainWords.runnerLink)
        }
    }

    private func open(_ link: URL?) { if let link { NSWorkspace.shared.open(link) } }

    private func leave(_ brain: Brain) { if BrainWords.signsOut(brain) { signOut(brain) } else { turnOff(brain) } }

    func turnOn(_ brain: Brain) {
        brainSheet = nil
        act("\(brain.title) couldn't be turned on") { try await $0.turnOn(brain) }
    }

    func install(_ install: BrainInstall) {
        act("The installer didn't start") { await $0.install(install) }
    }

    func signOut(_ brain: Brain) {
        act("\(brain.title) couldn't be signed out", done: BrainWords.signedOut(brain)) {
            try await $0.signOut(brain)
        }
    }

    func turnOff(_ brain: Brain) {
        act("\(brain.title) couldn't be turned off") { try await $0.turnOff(brain) }
    }

    func checkBrain(_ brain: Brain) { act("The self-test didn't start") { await $0.testBrain(brain) } }

    func useLocalModel(_ name: String) {
        act("The model couldn't be changed") { try await $0.useLocalModel(name) }
    }

    /// The brains in use, the main one first.
    var brainOrder: [Brain] { office?.brainSettings.order ?? brains.map(\.brain).filter { $0 == .claudeCode } }

    func setBrainOrder(_ order: [Brain]) {
        act("The order couldn't be changed") { try await $0.setBrainOrder(order) }
    }

    /// Puts `brain` where `other` is.
    func move(_ brain: Brain, to other: Brain) {
        guard brain != other, let place = brainOrder.firstIndex(of: other) else { return }
        var order = brainOrder.filter { $0 != brain }
        order.insert(brain, at: min(place, order.count))
        setBrainOrder(order)
    }

    /// The first question's answer: the others that are in use stay behind it.
    func useMainly(_ brain: Brain) {
        // Claude Code is there without a yes of its own, so somebody who mainly uses another one decides about it next.
        let found = brains.contains { $0.brain == .claudeCode && $0.path != nil }
        let others = brainOrder.filter { $0 != brain && ($0 != .claudeCode || found) }
        setBrainOrder([brain] + others)
        brainStep = .order
    }

    func finishBrainStep() {
        brainStep = nil
        if defaults.bool(forKey: Self.readinessSeenKey) { showReadiness = false }
        act("Your answer couldn't be saved") { try await $0.finishBrainStep() }
    }

    func setBrain(_ brain: Brain, for role: String) {
        act("The brain couldn't be changed") { try await $0.setBrain(brain, for: role) }
    }
}
