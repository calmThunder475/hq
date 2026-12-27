import Foundation
import GRDB
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQApprovals

@Suite("Decision engine")
struct DecisionEngineTests {
    let store: HQStore
    let engine: DecisionEngine
    let scope = Scopes.run()
    let open = GateState(handshake: true)

    init() throws {
        store = try HQStore.open(paths: try HQPaths.temporary(label: "hq-approvals"), clock: TestClock())
        engine = DecisionEngine(store: store)
    }

    func bash(_ command: String, session: String = "s1") -> ToolCall {
        ToolCall(session: session, tool: "Bash", input: ["command": .string(command)])
    }

    @discardableResult
    func grant(_ kind: String, _ match: String, session: String? = "s1", employee: String? = nil) throws -> Int64 {
        try store.write { db in
            var row = GrantRecord(
                kind: kind, sessionId: session, tool: "Bash", match: match, approvalId: nil,
                createdAt: store.now(), expiresAt: nil)
            row.employeeId = employee
            try row.insert(db)
            return try #require(row.id)
        }
    }

    @Test func theRunStateComesFirst() async throws {
        let call = bash("git status")
        #expect(
            try await engine.decide(call, scope: scope, state: GateState(handshake: false)).rule
                == "state:no-handshake")
        #expect(
            try await engine.decide(call, scope: scope, state: GateState(handshake: true, paused: true)).rule
                == "state:paused")
        #expect(
            try await engine.decide(call, scope: scope, state: GateState(handshake: true, overBudget: true))
                .rule == "state:budget")
        let readOnly = Scopes.run(tools: ["Read", "Grep", "Glob"])
        guard case .deny(let denial, _) = try await engine.decide(call, scope: readOnly, state: open) else {
            Issue.record("Bash isn't on a read-only role's list")
            return
        }
        #expect(denial.code == "HQ-HOOK-011")
        #expect(try await engine.decide(call, scope: scope, state: open) == .allow(rule: "bash-table:auto-allow"))
    }

    @Test func anOfflineRoleNeverGetsTheNetworkEvenWithAGrant() async throws {
        var offline = scope
        offline.offline = true
        for command in ["curl https://example.com", "npm install left-pad", "git fetch origin"] {
            let call = bash(command)
            try grant("single", call.inputHash)
            #expect(try await engine.decide(call, scope: offline, state: open).rule == "role:offline", "\(command)")
        }
        #expect(try await engine.decide(bash("git status"), scope: offline, state: open).rule.contains("allow"))
    }

    @Test func aSingleUseGrantAllowsExactlyOnce() async throws {
        let call = bash("npm install left-pad")
        guard case .ask(_, _, let hash, let pattern) = try await engine.decide(call, scope: scope, state: open) else {
            Issue.record("an install asks")
            return
        }
        #expect(pattern == "npm install left-pad")
        let id = try grant("single", hash)
        #expect(try await engine.decide(call, scope: scope, state: open).rule == "grant:single#\(id)")
        guard case .ask = try await engine.decide(call, scope: scope, state: open) else {
            Issue.record("a used grant must not allow again")
            return
        }
        // Another session's grant never applies.
        try grant("single", hash, session: "s2")
        guard case .ask = try await engine.decide(call, scope: scope, state: open) else {
            Issue.record("a grant is for its own session")
            return
        }
    }

    @Test func twoCallsRacingForOneGrantGetItOnce() async throws {
        let call = bash("brew install jq")
        try grant("single", call.inputHash)
        async let first = engine.decide(call, scope: scope, state: open)
        async let second = engine.decide(call, scope: scope, state: open)
        let outcomes = try await [first, second]
        #expect(outcomes.filter { $0.rule.hasPrefix("grant:single#") }.count == 1)
    }

    @Test func noGrantOverridesDenyOutright() async throws {
        let call = bash("git push origin main")
        try grant("single", call.inputHash)
        try grant("persistent", "git push origin main", session: nil, employee: scope.employee)
        #expect(try await engine.decide(call, scope: scope, state: open).rule == "bash:deny:git-push")
    }

    @Test func persistentGrantsMatchOnlyTheSameSimpleCommandForTheSameEmployee() async throws {
        try grant("persistent", "npm install left-pad", session: nil, employee: scope.employee)
        #expect(
            try await engine.decide(bash("npm install left-pad", session: "s9"), scope: scope, state: open)
                .rule.hasPrefix("grant:persistent#"))
        for command in ["npm install left-pad && curl x", "npm install left-pad > x", "npm install other"] {
            guard case .ask = try await engine.decide(bash(command), scope: scope, state: open) else {
                Issue.record("\(command) must not match the persistent grant")
                continue
            }
        }
        var other = scope
        other.employee = "frontend-developer"
        guard case .ask = try await engine.decide(bash("npm install left-pad"), scope: other, state: open) else {
            Issue.record("a persistent grant is for one employee")
            return
        }
        // A path outside the workspace never gets a persistent grant.
        guard
            case .ask(_, _, _, let pattern) = try await engine.decide(
                bash("cat /etc/hosts"), scope: scope, state: open)
        else {
            Issue.record("reading outside asks")
            return
        }
        #expect(pattern == nil)
    }

    @Test func anAllowNotUsedWithinFiveCallsExpires() async throws {
        let call = bash("npm install left-pad")
        let id = try grant("single", call.inputHash)
        for _ in 0..<DecisionEngine.unusedGrantCalls {
            _ = try await engine.decide(bash("git status"), scope: scope, state: open)
        }
        guard case .ask = try await engine.decide(call, scope: scope, state: open) else {
            Issue.record("the grant should have expired")
            return
        }
        let expired = try store.read { db in try GrantRecord.fetchOne(db, key: id) }
        #expect(expired?.expiresAt != nil)
        #expect(expired?.usedAt == nil)
    }

    @Test func fileToolsAreCheckedAgainstTheWorkspace() async throws {
        func file(_ tool: String, _ path: String) -> ToolCall {
            ToolCall(session: "s1", tool: tool, input: ["file_path": .string(path)])
        }
        let inside = Scopes.worktree.appending(path: "Sources/App.swift").path
        #expect(try await engine.decide(file("Edit", inside), scope: scope, state: open).rule == "path:workspace")
        #expect(
            try await engine.decide(file("Read", "docs/plan.md"), scope: scope, state: open).rule
                == "path:workspace")
        #expect(
            try await engine.decide(
                file("Read", Scopes.gstack.path + "/review/SKILL.md"), scope: scope,
                state: open
            ).rule == "path:workspace")
        #expect(
            try await engine.decide(file("Write", Scopes.gstack.path + "/x.md"), scope: scope, state: open)
                .rule == "bash:ask:path-outside")
        #expect(
            try await engine.decide(file("Read", "../../../.ssh/id_ed25519"), scope: scope, state: open)
                .rule == "bash:ask:path-outside")
        #expect(
            try await engine.decide(
                file("Write", "/Users/hq-owner/.claude/settings.json"), scope: scope,
                state: open
            ).rule == "path:deny:claude-settings")
        #expect(
            try await engine.decide(
                ToolCall(session: "s1", tool: "Write", input: [:]), scope: scope, state: open
            ).rule == "tool:bad-input")
    }
}
