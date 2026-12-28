import HQCanary
import HQRuntime
import SwiftUI

/// How the last self-test ended, in words, until the owner closes it.
struct SelfTestResult: Equatable {
    var passed: Bool
    var text: String

    /// Nil: the test couldn't start.
    init(_ report: CanaryReport?) {
        passed = report?.passed ?? false
        guard let report else {
            text = "The self-test couldn't start: HQ can't read Claude Code's version."
            return
        }
        let failed = report.failed.map(\.name.rawValue).joined(separator: ", ")
        text =
            report.passed
            ? "The self-test passed. Claude Code \(report.version) can take on work."
            : "The self-test failed\(failed.isEmpty ? "" : " (\(failed))"). New work stays paused."
    }

    init(error: any Error) {
        passed = false
        text = "The self-test couldn't run: \(error)"
    }
}

/// **Run self-test**, or what it's doing while it runs, wherever HQ says work waits for it. It asks first, because it
/// uses quota; the question belongs to the button, so it also shows over a sheet (trial-run finding 12).
struct SelfTestControl: View {
    let model: AppModel
    var id = "run-self-test"
    @State private var asking = false

    var body: some View {
        Group {
            if model.canaryRunning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Running self-test…").font(Theme.body)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("self-test-running")
            } else {
                Button("Run self-test") { asking = true }.accessibilityIdentifier(id)
            }
        }
        .confirmationDialog("Run the CLI self-test?", isPresented: $asking) {
            Button("Run self-test") { model.runCanary() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It uses \(CLICanary.expectedUse), in HQ's scratch folder, never in a project.")
        }
    }
}

struct SelfTestResultRow: View {
    let result: SelfTestResult
    let close: () -> Void

    var body: some View {
        InlineMessage(
            symbol: result.passed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
            tint: result.passed ? Theme.good : Theme.brick, meaning: result.passed ? "Passed" : "Failed"
        ) {
            Text(result.text).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("self-test-result")
        } buttons: {
            Button("Close") { close() }
        }
    }
}

/// Settings → Self-test: whether a new Claude Code version waits for the owner's yes.
struct SelfTestSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Ask me before testing a new version", isOn: $model.asksBeforeSelfTest)
                    .accessibilityIdentifier("self-test-asks")
            } footer: {
                Text("New work waits until a new Claude Code version passes. The test uses \(CLICanary.expectedUse).")
                    .font(Theme.label).foregroundStyle(Theme.textMuted)
            }
        }
        .formStyle(.grouped)
        .frame(width: 560)
    }
}
