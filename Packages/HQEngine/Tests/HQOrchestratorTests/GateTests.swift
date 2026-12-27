import Foundation
import HQApprovals
import HQModel
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

@Suite("Owner gate")
struct GateTests {
    let world: World
    let gate: OwnerGate

    init() throws {
        world = try World()
        gate = OwnerGate(store: world.store, redactor: world.store.redactor)
    }

    func ask(_ command: String) async -> Decision {
        await gate.decide(
            DecisionRequest(goal: "g1", task: "t1", sessionID: "s1", tool: "Bash", input: ["command": .string(command)])
        )
    }

    @Test func aRunThatIsNotRegisteredOrHasNotShakenHandsIsDenied() async throws {
        guard case .deny(let reason) = await ask("git status") else {
            Issue.record("an unregistered run must be denied")
            return
        }
        #expect(reason.hasPrefix("HQ-HOOK-005"))
        let scope = RunScope(
            goal: "g1", task: "t1", employee: "backend-developer", tools: OrchestratorConfig.workTools,
            worktree: world.paths.worktrees.appending(path: "g1/t1"), listenerFolder: world.paths.run)
        gate.register(scope)
        guard case .deny(let early) = await ask("git status") else {
            Issue.record("no handshake yet")
            return
        }
        #expect(early.hasPrefix("HQ-HOOK-005"))
        await gate.sessionStarted(goal: "g1", task: "t1", sessionID: "s1")
        #expect(await ask("git status") == .allow)
        guard case .deny(let push) = await ask("git push origin main") else {
            Issue.record("push is refused")
            return
        }
        #expect(push.hasPrefix("HQ-HOOK-002"))
        #expect(push.hasSuffix("Do not retry this command."))
        gate.unregister(goal: "g1", task: "t1")
        guard case .deny = await ask("git status") else {
            Issue.record("an ended run is denied")
            return
        }
    }
}

@Suite("Run observer")
struct RunObserverTests {
    static let fixtures = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/claude-2.1.353")

    func events(_ run: String) throws -> [AgentEvent] {
        let parser = StreamParser(redactor: Redactor())
        let text = try String(contentsOf: Self.fixtures.appending(path: "\(run)/stream.jsonl"), encoding: .utf8)
        return text.split(separator: "\n").flatMap { parser.parse(line: String($0)) }
    }

    @Test(arguments: ["run2-deadhook", "run3-deadhook", "run4-deadhook"])
    func aHookWithNoVerdictStopsTheRun(_ run: String) throws {
        var observer = RunObserver(
            check: HandshakeVerifier(expectedTools: []).start(), budget: BudgetMeter())
        observer.handshakeDone = true
        let stopped = try events(run).map { observer.observe($0) }
        #expect(stopped.contains(true), "the recorded hook_no_verdict notice must stop the run")
        guard case .handshakeFailed(let problems) = observer.outcome else {
            Issue.record("a lost hook ends the run as Blocked(.hooks)")
            return
        }
        #expect(problems.first?.hasPrefix("a hook gave no verdict") == true)
    }
}
