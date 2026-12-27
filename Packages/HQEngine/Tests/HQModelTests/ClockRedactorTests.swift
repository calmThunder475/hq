import Foundation
import HQTestSupport
import Testing

@testable import HQModel

@Suite("Clock and timeouts")
struct ClockTests {
    @Test func testClockResumesSleepersInDeadlineOrder() async throws {
        let clock = TestClock()
        let order = OrderLog()
        let start = clock.now()
        let late = Task {
            try await clock.sleep(for: .seconds(20)); await order.append("late")
        }
        let early = Task {
            try await clock.sleep(for: .seconds(10)); await order.append("early")
        }
        try await clock.waitForSleepers(2)
        clock.advance(by: .seconds(5))
        #expect(clock.sleeperCount == 2)
        // Once two sleepers are both resumed, their tasks race; so each deadline is passed on its own.
        clock.advance(by: .seconds(5))
        try await early.value
        #expect(clock.sleeperCount == 1, "only the earlier deadline is due at 10 s")
        #expect(await order.items == ["early"])
        clock.advance(by: .seconds(10))
        try await late.value
        #expect(await order.items == ["early", "late"])
        #expect(clock.now().timeIntervalSince(start) == 20)
    }

    @Test func cancellingASleeperThrows() async throws {
        let clock = TestClock()
        let sleeper = Task { try await clock.sleep(for: .seconds(60)) }
        try await clock.waitForSleepers(1)
        sleeper.cancel()
        await #expect(throws: CancellationError.self) { try await sleeper.value }
        #expect(clock.sleeperCount == 0)
    }

    @Test func pastDeadlineReturnsAtOnce() async throws {
        let clock = TestClock()
        try await clock.sleep(until: clock.now().addingTimeInterval(-1))
    }

    @Test func standardTimeoutsMatchTheContract() {
        let timeouts = Timeouts.standard
        #expect(timeouts.decideHold == .seconds(30))
        #expect(timeouts.hookRead > timeouts.decideHold)
        #expect(timeouts.hookSetting > timeouts.hookRead)
        #expect(timeouts.grantExpiry == .seconds(1800))
        let fast = timeouts.scaled(by: 0.01)
        #expect(fast.decideHold == .seconds(0.3))
        #expect(fast.limitRetryBackoff.count == 3)
    }
}

actor OrderLog {
    var items: [String] = []
    func append(_ item: String) { items.append(item) }
}

@Suite("Redactor")
struct RedactorTests {
    @Test(arguments: [
        "key sk-ant-api03-ABCDEFGHIJKLMNOPQRSTUV here",
        "token ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123",
        "aws AKIAABCDEFGHIJKLMNOP",
        "Authorization: Bearer abcdefghijklmnopqrstuvwxyz012345",
        "export API_KEY=supersecretvalue123",
        "password: hunter2hunter2",
        "-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----",
    ])
    func redactsKeyShapes(text: String) {
        let redacted = Redactor().redact(text)
        #expect(redacted.contains(Redactor.replacement), "\(text) → \(redacted)")
        #expect(!redacted.contains("ABCDEFGHIJKLMNOP"))
        #expect(!redacted.contains("supersecretvalue123"))
        #expect(!redacted.contains("hunter2hunter2"))
    }

    @Test func keepsTheLabelForAssignments() {
        #expect(Redactor().redact("API_KEY=supersecretvalue123") == "API_KEY=[redacted]")
    }

    @Test func registeredTokensAreRedactedAndForgotten() {
        let redactor = Redactor()
        let token = "launch-token-0123456789"
        redactor.register(token)
        #expect(redactor.redact("t=\(token)") == "t=[redacted]")
        redactor.forget(token)
        #expect(redactor.redact("t=\(token)") == "t=\(token)")
    }

    @Test func leavesOrdinaryTextAlone() {
        let text = "Ran swift test: 42 passed. Session 7f9c1e2a-1b2c-4d5e-8f90-123456789abc."
        #expect(Redactor().redact(text) == text)
    }

    /// Every recorded fixture is already redacted: running the Redactor over it changes nothing.
    @Test func fixturesAreAlreadyRedacted() throws {
        let fixtures = EngineFiles.url("Tests/Fixtures")
        let files = try #require(FileManager.default.enumerator(at: fixtures, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { ["json", "jsonl", "txt", "log"].contains($0.pathExtension) }
        #expect(files.count > 20)
        let redactor = Redactor()
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(redactor.redact(text) == text, "\(file.lastPathComponent) contains something key-shaped")
        }
    }
}

@Suite("Redactor patterns")
struct RedactorPatternTests {
    @Test func everyPatternCompiles() {
        #expect(Redactor().compiledPatternCount == Redactor.patternSources.count)
    }
}
