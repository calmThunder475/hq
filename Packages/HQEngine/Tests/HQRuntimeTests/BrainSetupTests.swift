import Foundation
import GRDB
import HQAdapters
import HQCanary
import HQModel
import HQOrchestrator
import HQStore
import HQTestSupport
import Testing

@testable import HQRuntime

/// Owner change 19: choosing, installing and signing in to Codex and Gemini from HQ, on stand-in programs. Neither real
/// program is installed, and nothing here opens a browser or reaches a provider.
@Suite("Codex and Gemini from HQ", .serialized)
struct BrainSetupTests {
    @Test func nothingRunsBeforeTurnOnAndInstall() async throws {
        let rig = try BrainRig(installed: true)
        try await rig.office.launch()
        #expect(await rig.line()?.words == "Off, installed")
        await rig.office.install(BrainInstall(.codex, from: .npm))
        await rig.office.signIn(.codex)
        await rig.office.testBrain(.codex)
        #expect(await rig.settled() == .off)
        #expect(rig.calls.isEmpty, "\(rig.calls)")
        try rig.unsetProgram()
        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .notInstalled)
        #expect(rig.calls.isEmpty, "Turn on installs nothing by itself: \(rig.calls)")
        await rig.tearDown()
    }

    /// The whole way there and back: Not installed, Not signed in, Self-test, Ready, and off after Sign out.
    @Test func fromNotInstalledToReadyAndBack() async throws {
        let rig = try BrainRig()
        try rig.set("program", BrainRig.program)
        try await rig.office.launch()
        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .notInstalled)
        await rig.office.install(BrainInstall(.codex, from: .npm))
        #expect(await rig.line()?.state == .installing)
        #expect(await rig.settled() == .notSignedIn)
        #expect(rig.calls.first?.contains("npm install -g @openai/codex") == true)
        #expect(!rig.calls.contains { $0.contains("sudo") })
        #expect(await rig.line()?.version == "1.2.3")

        await rig.office.signIn(.codex)
        #expect(await rig.line()?.state == .signingIn)
        try rig.set("answer")
        #expect(await rig.settled() == .ready)
        #expect(await rig.line()?.tested.count == 4)
        #expect(rig.calls.contains("browser opened by codex"))
        #expect(try await rig.office.staffPage().brains == [.claudeCode, .codex])
        try await rig.office.setBrain(.codex, for: "content-writer")
        #expect(rig.office.brains.settings.roles == ["content-writer": .codex])

        try await rig.office.signOut(.codex)
        #expect(await rig.line()?.state == .off)
        #expect(rig.calls.last == "codex logout")
        #expect(rig.office.brains.choices == [.claudeCode] && rig.office.brains.settings.roles.isEmpty)
        try rig.unset("answer")
        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .notSignedIn)

        let told = try await rig.office.activity().map(\.text)
        #expect(told.contains("You installed Codex: npm install -g @openai/codex"))
        #expect(told.contains("You turned on Codex") && told.contains("You signed in to Codex"))
        await rig.tearDown()
    }

    /// The program printed a token while signing in. It is in no file, log or row of HQ's, and HQ's own keys never reached
    /// the program.
    @Test(arguments: [Brain.codex, .gemini]) func aSignInPassesNothingThroughHQ(_ brain: Brain) async throws {
        let rig = try BrainRig(installed: true)
        try await rig.office.launch()
        try await rig.office.turnOn(brain)
        #expect(await rig.settled(brain) == .notSignedIn)
        await rig.office.signIn(brain)
        try rig.set("answer")
        #expect(await rig.settled(brain) == .ready)
        #expect(rig.calls.contains("browser opened by \(brain.command)"))
        #expect(!"\(await rig.office.brainLines())".contains("SECRET"))
        let files = FileManager.default.enumerator(at: rig.root.root, includingPropertiesForKeys: nil)
        var read = 0
        while let file = files?.nextObject() as? URL {
            guard let data = try? Data(contentsOf: file) else { continue }
            read += 1
            #expect(data.range(of: Data("tok-SECRET".utf8)) == nil, "\(file.path)")
        }
        #expect(read > 3)
        let keys = try String(contentsOf: rig.home.appending(path: "keys"), encoding: .utf8)
        #expect(Set(keys.split(separator: "\n")) == ["0"])
        await rig.tearDown()
    }

    @Test(arguments: [Brain.codex, .gemini]) func aClosedBrowserGoesBackToNotSignedIn(_ brain: Brain) async throws {
        let rig = try BrainRig(installed: true)
        try await rig.office.launch()
        try await rig.office.turnOn(brain)
        _ = await rig.settled(brain)
        await rig.office.signIn(brain)
        while !rig.calls.contains("browser opened by \(brain.command)") { try await Task.sleep(for: .milliseconds(20)) }
        await rig.office.cancelBrainWork(brain)
        #expect(await rig.settled(brain) == .notSignedIn)
        await rig.office.signIn(brain)
        try rig.set("answer", "no")
        #expect(await rig.settled(brain) == .notSignedIn)
        await rig.tearDown()
    }

    /// A fence that leaks, or that nobody tried, keeps the brain out of every list.
    @Test(arguments: ["escapes", "lazy"]) func aFailedSelfTestKeepsItUnselectable(_ flag: String) async throws {
        let rig = try BrainRig(installed: true)
        try rig.set("signed-in")
        try rig.set(flag)
        try await rig.office.launch()
        try await rig.office.turnOn(.codex)
        guard case .failed(let why, .test)? = await rig.settled() else { Issue.record("not failed"); return }
        #expect(why.contains(flag == "lazy" ? "never tried" : "It could write outside its folder."), "\(why)")
        #expect(try await rig.office.staffPage().brains == [.claudeCode])
        try await rig.office.setBrain(.codex, for: "content-writer")
        #expect(rig.office.brains.settings.roles.isEmpty)
        #expect(await rig.office.notices.contains { $0.id == "brain-codex-1.2.3" })
        try rig.unset(flag)
        await rig.office.testBrain(.codex)
        #expect(await rig.settled() == .ready)
        #expect(await rig.office.notices.isEmpty)
        await rig.tearDown()
    }

    @Test func aNewVersionIsTestedByItselfOnce() async throws {
        let rig = try BrainRig(installed: true)
        try rig.set("signed-in")
        try await rig.office.launch()
        try await rig.office.turnOn(.codex)
        #expect(await rig.settled() == .ready)
        func tests() -> Int { rig.calls.filter { $0.hasPrefix("codex exec") }.count }
        await rig.office.refresh()
        #expect(await rig.settled() == .ready && tests() == 1)
        try rig.set("version", "codex-cli 1.3.0")
        await rig.office.refresh()
        #expect(await rig.settled() == .ready && tests() == 2)
        try rig.set("version", "codex-cli 1.4.0")
        try rig.set("limit")
        for _ in 0..<2 {
            await rig.office.refresh()
            guard case .failed(let why, .test)? = await rig.settled() else { Issue.record("not failed"); return }
            #expect(why.contains("limit is used up") && tests() == 3)
        }
        #expect(rig.office.brains.choices == [.claudeCode])
        await rig.tearDown()
    }

    @Test func anAPIKeyIsntASignIn() async throws {
        let rig = try BrainRig(installed: true)
        try rig.set("paid")
        try await rig.office.launch()
        try await rig.office.turnOn(.codex)
        guard case .failed(let why, .signOut)? = await rig.settled() else { Issue.record("not failed"); return }
        #expect(why.contains("costs money") && !why.contains("sk-abc"))
        #expect(!rig.calls.contains { $0.hasPrefix("codex exec") })
        await rig.tearDown()
    }

    @Test func aMissingNpmAndAFailedInstallSayWhatToDo() async throws {
        let rig = try BrainRig()
        try rig.set("no-npm")
        try await rig.office.launch()
        try await rig.office.turnOn(.codex)
        _ = await rig.settled()
        await rig.office.install(BrainInstall(.codex, from: .npm))
        #expect(await rig.settled() == .failed("npm isn't on this Mac. It comes with Node.", fix: .getNode))
        try rig.unset("no-npm")
        try rig.set("npm-fails")
        await rig.office.install(BrainInstall(.codex, from: .npm))
        #expect(await rig.settled() == .failed("the installer stopped with an error (9).", fix: .install))
        #expect(await rig.line()?.said.contains("added 1 package") == true)
        #expect(try await !rig.office.activity().contains { $0.text.contains("installed") })
        await rig.tearDown()
    }

    @Test func usageIsCountedPerBrainAndOnlyClaudesCountsForTheReserve() async throws {
        let rig = try BrainRig()
        let store = rig.office.store, now = store.now()
        try store.write { db in
            try GoalRecord(id: "g1", title: "G", prompt: "p", workspaceKind: .none, createdAt: now, updatedAt: now)
                .insert(db)
            for (id, brain) in [("s1", Brain?.none), ("s2", .codex), ("s3", .codex)] {
                var row = SessionRecord(
                    id: id, goalId: "g1", taskId: "t1", purpose: "work", attempt: 1, resumed: false, startedAt: now)
                row.brain = brain
                try row.insert(db)
                var use = UsageRecord(
                    timestamp: now, goalId: "g1", sessionId: id, inputTokens: 100, outputTokens: 0,
                    cacheWriteTokens: 0, cacheReadTokens: 0, toolCalls: 0)
                try use.insert(db)
            }
        }
        let goal = try #require(try await rig.office.usage().first)
        #expect(
            goal.runs == 3 && goal.brains.map(\.line) == ["Claude Code 1 run, 100 tokens", "Codex 2 runs, 200 tokens"])
        #expect(try rig.office.recentTokens() == 100)
        await rig.tearDown()
    }
}
