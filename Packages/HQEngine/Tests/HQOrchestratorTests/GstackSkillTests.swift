import Foundation
import HQApprovals
import HQModel
import HQStore
import HQTestSupport
import Testing

@testable import HQAdapters
@testable import HQOrchestrator

/// M4: phases map to installed gstack skills, loaded through HQ's own plugin folder (spikes S1, S4).
@Suite("gstack skills")
struct GstackSkillTests {
    /// A tiny gstack install: a VERSION, a `bin/`, and the named skills (folder → `name:`).
    static func install(_ skills: [String: String], version: String = "9.9.9") throws -> GstackInstall {
        let root = FileManager.default.temporaryDirectory.appending(path: "hq-gstack-\(UUID().uuidString)/gstack")
        try FileManager.default.createDirectory(at: root.appending(path: "bin"), withIntermediateDirectories: true)
        try version.write(to: root.appending(path: "VERSION"), atomically: true, encoding: .utf8)
        for (folder, name) in skills {
            let dir = root.appending(path: folder)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try "---\nname: \(name)\ndescription: x\n---\n# \(name)\n".write(
                to: dir.appending(path: "SKILL.md"), atomically: true, encoding: .utf8)
        }
        return try #require(GstackInstall.scan(root))
    }

    func executor(_ world: World, gstack: GstackPlugin?) -> RunExecutor {
        var config = OrchestratorConfig()
        config.staff = RoleCardRunTests.staff
        config.gstack = gstack
        return RunExecutor(
            store: world.store, adapter: world.fake(try! Scenario.bundled("happy")),
            gate: OwnerGate(store: world.store, redactor: Redactor()), config: config,
            budget: BudgetMeter(), live: LiveRuns())
    }

    func request(_ world: World, role: String, purpose: RunPurpose, phase: Phase? = nil) -> RunRequest {
        var request = RunRequest(
            goal: "g1", task: "t1", role: role, purpose: purpose, attempt: 1, prompt: "x",
            workingDirectory: world.paths.worktrees.appending(path: "g1/t1"))
        request.phase = phase
        return request
    }

    @Test func theScanReadsSkillNamesNotFolderNames() throws {
        let install = try Self.install(["ship": "gstack-ship", "review": "review"])
        #expect(install.version == "9.9.9")
        #expect(Set(install.skills.keys) == ["gstack-ship", "review"])
        #expect(GstackInstall.scan(URL(filePath: "/nonexistent")) == nil)
    }

    @Test func everyPhaseSkillOnTheRealInstallIsMappedAndShipNeverLoads() {
        #expect(SkillMap.phases[.ship] == [])
        #expect(SkillMap.all.isDisjoint(with: SkillMap.forbidden))
        for phase in Phase.allCases { #expect(SkillMap.phases[phase] != nil, "\(phase)") }
        // On this Mac's gstack, when installed, every mapped skill exists under its name.
        let home = FileManager.default.homeDirectoryForCurrentUser
        if let real = GstackInstall.scan(home.appending(path: ".claude/skills/gstack")) {
            // gstack 1.116 has no "qa"; the QA cards' own checklist takes its place (`SkillMap.missing`).
            let gone = SkillMap.all.subtracting(real.skills.keys).subtracting(["qa"])
            #expect(gone.isEmpty, "\(gone)")
        }
    }

    @Test func thePluginFolderLinksOnlyPhaseSkillsAndTheHomeIsSeeded() throws {
        let install = try Self.install([
            "review": "review", "ship": "gstack-ship", "land-and-deploy": "land-and-deploy",
        ])
        let scratch = FileManager.default.temporaryDirectory.appending(path: "hq-scratch-\(UUID().uuidString)")
        let plugin = try GstackPlugin.build(install, scratch: scratch)
        let linked = try FileManager.default.contentsOfDirectory(atPath: plugin.folder.appending(path: "skills").path)
        #expect(linked == ["review"])
        let manifest = try String(
            contentsOf: plugin.folder.appending(path: ".claude-plugin/plugin.json"), encoding: .utf8)
        #expect(manifest.contains("\"hq-gstack\""))
        #expect(try GstackPlugin.build(install, scratch: scratch) == plugin, "a rebuild is a no-op")
        let home = try GstackPlugin.home(project: "../escape", scratch: scratch)
        #expect(home.path.hasPrefix(scratch.appending(path: "projects").path))
        #expect(!home.path.contains(".."))
        let config = try String(contentsOf: home.appending(path: "config.yaml"), encoding: .utf8)
        #expect(config.contains("telemetry: off"))
        #expect(config.contains("update_check: false"))
    }

    @Test func aReviewRunGetsItsSkillThroughThePluginAndTheGateAllowsOnlyThat() throws {
        let world = try World()
        let install = try Self.install(["review": "review", "careful": "careful"])
        let plugin = try GstackPlugin.build(install, scratch: world.paths.scratch)
        let executor = executor(world, gstack: plugin)
        let (request, scope) = try executor.prepare(request(world, role: "tech-lead", purpose: .review))
        let limits = try #require(request.limits)
        #expect(limits.pluginDirs == [plugin.folder])
        #expect(limits.tools.contains("Skill"))
        #expect(scope.tools.contains("Skill"), "the handshake expects what the CLI gets")
        #expect(scope.skills == ["hq-gstack:review"])
        #expect(limits.environment["GSTACK_HOME"]?.hasPrefix(world.paths.scratch.path) == true)
        #expect(limits.systemPrompt?.contains("`hq-gstack:review`") == true)
        #expect(scope.allows(install.root.appending(path: "review/SKILL.md").path, .read))
        #expect(!scope.allows(install.root.appending(path: "review/SKILL.md").path, .write))
        let allowed = DecisionEngine.rules(
            ToolCall(session: "s", tool: "Skill", input: ["skill": "hq-gstack:review"]), scope: scope)
        let other = DecisionEngine.rules(
            ToolCall(session: "s", tool: "Skill", input: ["skill": "gstack-ship"]), scope: scope)
        #expect(allowed == .allow(rule: "tool:skill"))
        #expect(other.rule == "tool:skill" && other != .allow(rule: "tool:skill"))
    }

    @Test func planningKeepsHQsPromptAndAMissingSkillFallsBackAndIsReported() throws {
        let world = try World()
        let install = try Self.install(["careful": "careful"])
        let executor = executor(world, gstack: try GstackPlugin.build(install, scratch: world.paths.scratch))
        let (plan, planScope) = try executor.prepare(request(world, role: "ceo", purpose: .plan))
        #expect(plan.limits?.pluginDirs == [])
        #expect(!planScope.tools.contains("Skill"))
        let review = request(world, role: "tech-lead", purpose: .review)
        let (prepared, scope) = try executor.prepare(review)
        #expect(!scope.tools.contains("Skill"), "no installed skill for the phase: no Skill tool")
        #expect(executor.fallbacks(for: review) == ["review"])
        #expect(prepared.limits?.systemPrompt?.contains("Fallback checklist") == true)
        var report = Report(
            goal: "g1", title: "T", size: .small, workspace: .none, branch: "hq/g1", tasks: [], files: [],
            usage: Report.Usage(toolCalls: 0, tokens: 0), left: [], generatedAt: Date(timeIntervalSince1970: 0))
        report.fallbacks = ["t1 (tech-lead): review"]
        #expect(ReportRenderer.markdown(report).contains("## Steps that used the written checklist"))
        var old = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(report)) as? [String: Any] ?? [:]
        old["fallbacks"] = nil
        let decoded = try JSONDecoder().decode(Report.self, from: try JSONSerialization.data(withJSONObject: old))
        #expect(decoded.fallbacks == [], "a report saved before M4 still loads")
    }
}
