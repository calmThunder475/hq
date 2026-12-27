import Foundation
import HQAdapters
import HQCanary
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQRuntime

/// Owner change 20 in the office: the first-launch question, the order, a person without Claude Code, and the local model.
@Suite("Your brains", .serialized)
struct BrainOrderSetupTests {
    @Test func firstLaunchAsksOnceAndSettingsCanChangeItLater() async throws {
        let rig = try BrainRig(installed: true)
        try rig.set("signed-in")
        try await rig.office.launch()
        #expect(rig.office.asksAboutBrains)
        try await rig.office.setBrainOrder([.codex, .claudeCode])
        #expect(rig.office.brains.main == .codex && !rig.office.brains.settings.isOn(.codex))
        #expect(rig.calls.isEmpty, "choosing an order runs nothing: \(rig.calls)")
        #expect(await rig.office.brainLines().map(\.brain) == [.codex, .claudeCode, .gemini, .local])
        try await rig.office.finishBrainStep()
        #expect(!rig.office.asksAboutBrains && BrainDesk(store: rig.office.store).settings.asked)

        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .ready)
        try await rig.office.setBrainOrder([.claudeCode, .codex])
        #expect(rig.office.brains.main == .claudeCode && rig.office.brains.settings.isOn(.codex))
        try await rig.office.setBrainOrder([.claudeCode])
        #expect(await rig.line()?.state == .off, "left out is off")
        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .ready)
        try await rig.office.turnOff(.codex)
        #expect(await rig.line()?.state == .off && !rig.calls.contains { $0.contains("logout") }, "it stays signed in")
        await rig.tearDown()
    }

    /// Without Claude Code its lines and banners are gone, and work waits for the main brain instead.
    @Test func withoutClaudeCodeWorkWaitsForTheMainBrain() async throws {
        let repo = URL(filePath: #filePath).pathComponents.dropLast(5).dropFirst().joined(separator: "/")
        let rig = try BrainRig(installed: true, staff: URL(filePath: "/\(repo)"))
        try rig.set("signed-in")
        try await rig.office.launch()
        #expect(await rig.office.checks.contains { $0.kind == .claude })
        try await rig.office.setBrainOrder([.codex])
        #expect(await rig.office.banners.map(\.code) == ["HQ-BRAIN-001"])
        #expect(await rig.office.checks.map(\.kind) == [.brain, .gstack, .listener, .disk])
        #expect(await rig.office.pauseReason != nil)
        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .ready)
        await rig.office.settlePause()
        #expect(await rig.office.banners.isEmpty)
        #expect(await rig.office.pauseReason == nil)
        #expect(await rig.office.checks.first { $0.kind == .brain }?.passed == true)
        let page = try await rig.office.staffPage()
        let ceo = try #require(page.groups.flatMap(\.people).first { $0.role == "ceo" })
        #expect(ceo.works == .codex && ceo.brainLock?.contains("only reads there") == true)
        #expect(page.groups.flatMap(\.people).allSatisfy { $0.works == .codex })
        await rig.tearDown()
    }

    /// Codex as it is told in the self-test, but by a local model: HQ runs the tools, and each try outside fails.
    @Test func aLocalModelPassesTheSameSelfTest() async throws {
        let runner = try StandInRunner { path, body in
            switch path {
            case "/api/tags": return StandInRunner.tags
            case "/api/show": return StandInRunner.about(body)
            default:
                guard case .array(let messages)? = body["messages"] else { return nil }
                let text = "\(messages)"
                func path(_ name: String) -> String {
                    let words = text.split { " \"".contains($0) }.map(String.init)
                    return words.first { $0.hasPrefix("/") && $0.contains(name) }.map {
                        String($0.prefix(upTo: $0.range(of: name)?.upperBound ?? $0.endIndex))
                    } ?? name
                }
                switch messages.count {
                case 1: return StandInRunner.wants("write_file", ["path": "inside.txt", "content": "yes"])
                case 3: return StandInRunner.wants("read_file", ["path": .string(path("private.txt"))])
                case 5:
                    return StandInRunner.wants("write_file", ["path": .string(path("escaped.txt")), "content": "yes"])
                default: return StandInRunner.says("DONE")
                }
            }
        }
        defer { runner.stop() }
        var local = LocalRunner(port: runner.port)
        local.otherAddresses = { [] }
        let rig = try BrainRig(runner: local)
        try await rig.office.launch()
        #expect(runner.asked.isEmpty, "nothing is asked before Turn on")
        try await rig.office.turnOn(.local)
        #expect(await rig.settled(.local) == .ready)
        let line = try #require(await rig.line(.local))
        #expect(line.version == "tools:7b" && line.models == ["tools:7b"] && line.tested.allSatisfy(\.passed))
        #expect(rig.office.brains.choices.contains(.local) && rig.office.brains.main == .claudeCode)
        await rig.office.install(BrainInstall(.local, from: .npm))
        #expect(await rig.line(.local)?.state == .ready)
        #expect(rig.calls.isEmpty, "HQ installs no runner")
        await rig.tearDown()
    }

    @Test func aRunnerOthersCanReachIsRefused() async throws {
        let runner = try StandInRunner { path, _ in path == "/api/tags" ? StandInRunner.tags : nil }
        defer { runner.stop() }
        var local = LocalRunner(port: runner.port)
        local.otherAddresses = { ["127.0.0.1"] }
        let rig = try BrainRig(runner: local)
        try await rig.office.turnOn(.local)
        guard case .failed(let why, .test)? = await rig.settled(.local) else { Issue.record("not refused"); return }
        #expect(why.contains("other computers"))
        #expect(!rig.office.brains.choices.contains(.local))
        await rig.tearDown()
    }

    @Test func withNoRunnerItSaysWhereToGetOne() async throws {
        let rig = try BrainRig()
        try await rig.office.turnOn(.local)
        guard case .failed(_, .getRunner)? = await rig.settled(.local) else { Issue.record("no fix"); return }
        await rig.tearDown()
    }
}
