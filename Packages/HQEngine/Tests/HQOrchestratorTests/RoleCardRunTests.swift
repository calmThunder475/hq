import Foundation
import HQApprovals
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// M4: a run whose role has a card gets the card's tools (within its purpose), model and prompt.
@Suite("Role cards in runs")
struct RoleCardRunTests {
    static let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let staff = StaffLibrary.load(
        roles: repo.appending(path: "Staff/roles"), handbook: repo.appending(path: "Company/handbook.md"))

    func executor(_ world: World) -> RunExecutor {
        var config = OrchestratorConfig()
        config.staff = Self.staff
        return RunExecutor(
            store: world.store, adapter: world.fake(try! Scenario.bundled("happy")),
            gate: OwnerGate(store: world.store, redactor: Redactor()), config: config,
            budget: BudgetMeter(), live: LiveRuns())
    }

    func request(_ world: World, role: String, purpose: RunPurpose) -> RunRequest {
        RunRequest(
            goal: "g1", task: "t1", role: role, purpose: purpose, attempt: 1, prompt: "x",
            workingDirectory: world.paths.worktrees.appending(path: "g1/t1"))
    }

    @Test func aCardedRunGetsTheCardsModelPromptAndTools() throws {
        let world = try World()
        let (request, scope) = try executor(world).prepare(request(world, role: "backend-developer", purpose: .work))
        let limits = try #require(request.limits)
        #expect(limits.model == "sonnet")
        #expect(limits.systemPrompt?.hasPrefix("# HQ handbook") == true)
        #expect(limits.systemPrompt?.contains("# Your role: Backend developer") == true)
        #expect(Set(limits.tools) == ["Read", "Grep", "Glob", "Edit", "Write", "Bash"])
        #expect(scope.tools == Set(limits.tools), "the gate and the CLI agree")
        #expect(limits.worktreeWritable)
    }

    @Test func thePurposeCapsTheCard() throws {
        let world = try World()
        let executor = executor(world)
        #expect(
            executor.tools(for: request(world, role: "tech-lead", purpose: .review)) == [
                "Read", "Grep", "Glob", "Bash",
            ])
        #expect(executor.tools(for: request(world, role: "tech-lead", purpose: .plan)) == ["Read", "Grep", "Glob"])
        #expect(
            executor.tools(for: request(world, role: "market-researcher", purpose: .meeting))
                == ["Read", "Grep", "Glob", "WebSearch", "WebFetch"])
        #expect(
            executor.tools(for: request(world, role: "qa-engineer", purpose: .qa)) == ["Read", "Grep", "Glob", "Bash"])
        #expect(
            executor.tools(for: request(world, role: "someone-uncarded", purpose: .work))
                == OrchestratorConfig.workTools, "no card: the purpose defaults")
    }

    @Test func offlineRolesHaveNoNetworkWhateverTheirCardSays() throws {
        let world = try World()
        var config = OrchestratorConfig()
        config.staff = Self.staff
        config.staff.cards["data-analyst"]?.tools.formUnion(["WebSearch", "WebFetch"])
        let executor = RunExecutor(
            store: world.store, adapter: world.fake(try Scenario.bundled("happy")),
            gate: OwnerGate(store: world.store, redactor: Redactor()), config: config,
            budget: BudgetMeter(), live: LiveRuns())
        let (request, scope) = try executor.prepare(request(world, role: "data-analyst", purpose: .work))
        #expect(scope.offline)
        #expect(scope.tools == ["Read", "Grep", "Glob", "Edit", "Write", "Bash"])
        #expect(request.limits?.allowedDomains.isEmpty == true)
        #expect(!executor.scope(for: self.request(world, role: "market-researcher", purpose: .work)).offline)
    }

    @Test func aDocumentsOnlyRoleWritesOnlyItsDocsFolder() throws {
        let world = try World()
        let (request, scope) = try executor(world).prepare(request(world, role: "product-manager", purpose: .work))
        let docs = world.paths.scratch.appending(path: "g1/docs")
        #expect(scope.allows(docs.appending(path: "spec.md").path, .write))
        #expect(!scope.allows(request.workingDirectory.appending(path: "Sources/x.swift").path, .write))
        #expect(scope.allows(request.workingDirectory.appending(path: "README.md").path, .read))
        let limits = try #require(request.limits)
        #expect(!limits.worktreeWritable)
        let (allowed, disallowed) = ClaudeCodeAdapter.fileRules(limits, worktree: request.workingDirectory)
        // Finding 18: absolute (`//`) rules. A relative deny also covers the documents folder the CLI was given.
        let worktree = request.workingDirectory.standardizedFileURL.path
        #expect(allowed.contains("Edit(/\(docs.standardizedFileURL.path)/**)"))
        #expect(!allowed.contains("Edit(/\(worktree)/**)"))
        #expect(disallowed.contains("Edit(/\(worktree)/**)"))
        #expect(allowed.contains("Read(/\(worktree)/**)"))
        #expect((allowed + disallowed).allSatisfy { $0.contains("(//") }, "\(allowed) \(disallowed)")
        #expect(scope.allows(world.paths.scratch.appending(path: "g1/notes/t0.md").path, .read))
        #expect(!scope.allows(world.paths.scratch.appending(path: "g1/notes/t0.md").path, .write))
        #expect(FileManager.default.fileExists(atPath: docs.path), "the docs folder is made for the run")
    }

    @Test func aDocsFileCanBeInTheGoalsDocsFolder() async throws {
        let world = try World()
        let worktree = world.paths.worktrees.appending(path: "g1/t1")
        let scratch = world.paths.scratch.appending(path: "g1")
        try FileManager.default.createDirectory(at: worktree, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: scratch.appending(path: "docs"), withIntermediateDirectories: true)
        try "x".write(to: scratch.appending(path: "docs/notes.md"), atomically: true, encoding: .utf8)
        let check = DoneWhenCheck(commands: DeferredCommands())
        #expect(await check.check([.file("docs/notes.md")], in: worktree, documents: scratch).failures.isEmpty)
        #expect(await check.check([.file("docs/notes.md")], in: worktree).failures == ["docs/notes.md doesn't exist"])
        #expect(!(await check.check([.file("notes.md")], in: worktree, documents: scratch)).failures.isEmpty)
    }
}
