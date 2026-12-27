import Foundation
import HQCanary
import HQOrchestrator

/// A new Claude Code version tests itself (trial finding 21): the owner hears only when it doesn't pass.
extension Office {
    /// Settings → Self-test. True: a new version waits until the owner starts the test.
    public func setAsksBeforeSelfTest(_ asks: Bool) async {
        guard asks != asksBeforeSelfTest else { return }
        asksBeforeSelfTest = asks
        await refresh()
    }

    /// Starts the test in the background, once per version and launch. Without a sign-in it could only fail, so it
    /// waits for that.
    func testNewVersion(_ inputs: ReadinessInputs) {
        guard inputs.testsItself, !canaryRunning, case .needsCanary(let version) = inputs.canary,
            ReadinessProbe.signedIn(inputs.authStatusJSON), selfTested != version
        else { return }
        selfTested = version
        Task { await self.selfTest(version) }
    }

    private func selfTest(_ version: String) async {
        let ending: String
        do {
            guard let report = try await runCanary() else { return }
            guard !report.passed else { return }
            ending = "failed the self-test (\(report.failed.map(\.name.rawValue).joined(separator: ", ")))"
        } catch {
            ending = "couldn't be tested (\(store.redactor.redact(String(describing: error))))"
        }
        selfTestNotice = OwnerNotice(
            id: "self-test-\(version)",
            text: "Claude Code \(version) \(ending), so new work is paused. Run the self-test again from the banner, "
                + "or go back to the previous version.")
    }

    public func dismissSelfTestNotice() { selfTestNotice = nil }
}
