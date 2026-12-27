import Foundation
import GRDB
import HQAdapters
import HQModel
import HQStore
import Synchronization
import Testing

@testable import HQOrchestrator

/// Records every request the orchestrator sends, then hands it to the fake.
final class RecordingAdapter: AgentAdapter {
    let inner: any AgentAdapter
    let requests = Mutex<[RunRequest]>([])

    init(_ inner: any AgentAdapter) { self.inner = inner }

    func start(_ request: RunRequest, gate: any ApprovalGate) -> AgentRun {
        requests.withLock { $0.append(request) }
        return inner.start(request, gate: gate)
    }
}

@Suite("Approval answers")
struct ApprovalAnswerTests {
    struct Held {
        var orchestrator: Orchestrator
        var adapter: RecordingAdapter
        var approval: ApprovalRecord
    }

    func held(_ world: World) async throws -> Held {
        let adapter = RecordingAdapter(world.fake(try Scenario.bundled("needs-approval")))
        let orchestrator = world.orchestrator(adapter)
        try await orchestrator.createGoal(
            id: "g1", title: "Add a greeting", prompt: "Write a greeting file.", kind: .none)
        _ = try await orchestrator.advance("g1")
        let approval = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db) })
        return Held(orchestrator: orchestrator, adapter: adapter, approval: approval)
    }

    func grants(_ world: World, _ kind: String) throws -> [GrantRecord] {
        try world.store.read { db in try GrantRecord.filter(Column("kind") == kind).fetchAll(db) }
    }

    @Test func alwaysForThisEmployeeWritesAPersistentGrantThatEmergencyStopRevokes() async throws {
        let world = try World()
        let held = try await held(world)
        let (orchestrator, approval) = (held.orchestrator, held.approval)
        try await orchestrator.answerApproval(approval.id, answer: .alwaysForEmployee)
        let grant = try #require(try grants(world, "persistent").first)
        #expect(grant.match == "npm install -g left-pad")
        #expect(grant.employeeId == (try world.task("g1", "t2")).role)
        #expect(grant.sessionId == nil)
        #expect(try grants(world, "single").count == 1, "the held call itself still gets its single-use grant")
        #expect(try world.task("g1", "t2").resumeNote?.contains("the same command from now on") == true)
        _ = try await orchestrator.emergencyStop()
        #expect(try grants(world, "persistent").allSatisfy { $0.revokedAt != nil })
    }

    @Test func aNetworkGrantReachesOnlyTheResumedRun() async throws {
        let world = try World()
        let held = try await held(world)
        let (orchestrator, adapter, approval) = (held.orchestrator, held.adapter, held.approval)
        #expect(Orchestrator.offeredDomains(approval) == ["registry.npmjs.org"])
        try await orchestrator.answerApproval(approval.id, answer: .allowNetwork(domains: ["registry.npmjs.org"]))
        _ = try await orchestrator.advance("g1")
        let requests = adapter.requests.withLock { $0 }
        let resumed = requests.filter { $0.resume?.sessionID == approval.sessionId }
        #expect(!resumed.isEmpty)
        #expect(resumed.allSatisfy { $0.limits?.allowedDomains == ["registry.npmjs.org"] })
        let fresh = requests.filter { $0.resume == nil }
        #expect(!fresh.isEmpty)
        #expect(fresh.allSatisfy { $0.limits?.allowedDomains == [] }, "the next run doesn't get the domain")
        // Found in the first live run: the sandbox hides ~/.gitconfig and git stops on it.
        #expect(requests.allSatisfy { $0.limits?.environment["GIT_CONFIG_GLOBAL"] == "/dev/null" })
    }

    @Test func onlyOfferedDomainsAndPatternsCanBeGranted() async throws {
        let world = try World()
        let held = try await held(world)
        let (orchestrator, approval) = (held.orchestrator, held.approval)
        await #expect(throws: OrchestratorError.notAnswerable(approval.id)) {
            try await orchestrator.answerApproval(approval.id, answer: .allowNetwork(domains: ["evil.example.com"]))
        }
        await #expect(throws: OrchestratorError.notAnswerable(approval.id)) {
            try await orchestrator.answerApproval(approval.id, answer: .allowNetwork(domains: []))
        }
        try world.store.write { db in
            try db.execute(sql: "UPDATE approvals SET pattern = NULL WHERE id = ?", arguments: [approval.id])
        }
        await #expect(throws: OrchestratorError.notAnswerable(approval.id)) {
            try await orchestrator.answerApproval(approval.id, answer: .alwaysForEmployee)
        }
        let after = try #require(try world.store.read { db in try ApprovalRecord.fetchOne(db, key: approval.id) })
        #expect(after.state == .pending, "a refused answer changes nothing")
        #expect(try world.store.read { db in try GrantRecord.fetchCount(db) } == 0)
    }
}
