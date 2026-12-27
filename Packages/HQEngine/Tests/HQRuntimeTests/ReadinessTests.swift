import Foundation
import HQCanary
import Testing

@testable import HQRuntime

struct ReadinessTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func inputs(
        cli: URL? = URL(filePath: "/opt/homebrew/bin/claude"), version: String? = "2.1.353",
        auth: String? = #"{"loggedIn":true,"email":"x@example.com"}"#, gstack: String? = "1.113.1",
        listener: String? = nil, canary: CLIReadiness = .recorded(version: "2.1.353"), free: Int? = 80
    ) -> ReadinessInputs {
        ReadinessInputs(
            cli: cli, version: version, authStatusJSON: auth, gstackVersion: gstack, listenerProblem: listener,
            canary: canary, freeGigabytes: free)
    }

    @Test func everythingReadyPassesEveryLineAndNeedsNoBanner() {
        let checks = Readiness.checks(inputs())
        #expect(checks.map { $0.kind } == ReadinessCheck.Kind.allCases.filter { $0 != .brain })
        #expect(checks.allSatisfy { $0.passed })
        #expect(checks.allSatisfy { $0.fix == nil })
        #expect(Readiness.canRunRealWork(checks))
        #expect(Readiness.banners(inputs(), at: Self.now).isEmpty)
        #expect(Readiness.pauseReason(Readiness.banners(inputs(), at: Self.now)) == nil)
    }

    @Test func signInReadsOnlyLoggedIn() {
        #expect(ReadinessProbe.signedIn(#"{"loggedIn":true}"#))
        #expect(!ReadinessProbe.signedIn(#"{"loggedIn":false}"#))
        #expect(!ReadinessProbe.signedIn(#"{"loggedIn":"true"}"#))
        #expect(!ReadinessProbe.signedIn("not json"))
        #expect(!ReadinessProbe.signedIn(nil))
        let line = Readiness.checks(inputs(auth: #"{"loggedIn":true,"email":"x@example.com"}"#))[1]
        #expect(!line.detail.contains("example.com"))
    }

    @Test func missingCLIFailsAndPausesStarts() {
        let state = inputs(cli: nil, version: nil, canary: .missing)
        let checks = Readiness.checks(state)
        #expect(checks.first?.passed == false)
        #expect(checks.first?.fix?.contains("Settings") == true)
        #expect(!Readiness.canRunRealWork(checks))
        let banners = Readiness.banners(state, at: Self.now)
        #expect(banners.map { $0.code } == ["HQ-CANARY-001"])
        #expect(Readiness.pauseReason(banners)?.hasPrefix("HQ-CANARY-001") == true)
    }

    /// Trial finding 21: passing is no news; the readiness line keeps it.
    @Test func aVersionThatPassedShowsNoBanner() {
        let state = inputs(version: "2.2.0", canary: .tolerant(version: "2.2.0"))
        let banners = Readiness.banners(state, at: Self.now)
        #expect(banners.isEmpty)
        #expect(Readiness.checks(state).first { $0.kind == .canary }?.detail.contains("passed the self-test") == true)
        #expect(Readiness.pauseReason(banners) == nil)
        #expect(Readiness.canRunRealWork(Readiness.checks(state)))
    }

    @Test func failedCanaryNamesTheChecksAndPauses() {
        let state = inputs(version: "2.2.0", canary: .failed(version: "2.2.0", checks: [.sandbox, .restricted]))
        let banners = Readiness.banners(state, at: Self.now)
        #expect(banners[0].code == "HQ-CANARY-004")
        #expect(banners[0].sentence.contains("sandbox"))
        #expect(banners[0].fixTitle == "Run self-test")
        #expect(banners[0].checkedAt == Self.now)
        let line = Readiness.checks(state).first { $0.kind == .canary }
        #expect(line?.passed == false)
        #expect(line?.fix?.contains("previous version") == true)
    }

    @Test func listenerDownPauses() {
        let state = inputs(listener: "bind failed", canary: .tolerant(version: "2.2.0"))
        let banners = Readiness.banners(state, at: Self.now)
        #expect(banners.map { $0.code } == ["HQ-LISTENER-001"])
        #expect(banners[0].fix == .restartListener)
        #expect(Readiness.pauseReason(banners)?.hasPrefix("HQ-LISTENER-001") == true)
        #expect(!Readiness.canRunRealWork(Readiness.checks(state)))
    }

    @Test func lowOrUnknownDiskFailsItsLineButNotRealWork() {
        for free in [2, nil] as [Int?] {
            let checks = Readiness.checks(inputs(free: free))
            #expect(checks.last?.passed == false)
            #expect(Readiness.canRunRealWork(checks))
        }
    }

    @Test func gstackMissingIsAFailedLineWithTheFallbackNamed() {
        let checks = Readiness.checks(inputs(gstack: nil))
        let line = checks.first { $0.kind == .gstack }
        #expect(line?.passed == false)
        #expect(line?.fix?.contains("checklists") == true)
        #expect(Readiness.canRunRealWork(checks))
    }

    @Test func gstackVersionIsReadFromItsFile() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "hq-home-\(UUID().uuidString)")
        let folder = home.appending(path: ".claude/skills/gstack")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(ReadinessProbe.gstackVersion(home: home) == nil)
        try "1.113.1\n".write(to: folder.appending(path: "VERSION"), atomically: true, encoding: .utf8)
        #expect(ReadinessProbe.gstackVersion(home: home) == "1.113.1")
        #expect((ReadinessProbe.freeGigabytes(at: home.appending(path: "not/yet/made")) ?? -1) >= 0)
    }

    /// Trial-run finding 11: the owner reads "Claude Code 2.2.0", never "claude 2.2.0".
    @Test func everySentenceCallsItClaudeCode() {
        let states: [CLIReadiness] = [
            .recorded(version: "2.2.0"), .tolerant(version: "2.2.0"), .needsCanary(version: "2.2.0"),
            .failed(version: "2.2.0", checks: [.sandbox]), .missing,
        ]
        for state in states {
            let words = [
                ReadinessProbe.canaryCheck(state).detail, ReadinessProbe.banner(state, at: Self.now)?.sentence,
            ]
            for text in words.compactMap({ $0 }) { #expect(!text.contains("claude "), "\(text)") }
        }
        #expect(ReadinessProbe.canaryCheck(.needsCanary(version: "2.2.0")).detail == "Claude Code 2.2.0 is new to HQ")
    }
}
