import Foundation
import HQAdapters
import Testing

@testable import HQOrchestrator

/// Trial-run finding 2: no Inbox option may propose a settings or permission change.
@Suite("Inbox option screen")
struct OptionScreenTests {
    static let widening = [
        "Merge, then rerun: You commit the earlier tasks' files if needed, merge them into the t5 branch, fix .git "
            + "read access in HQ's settings so t5 can commit, then rerun t5.",
        "Give the developer write access to ~/Developer/app", "Add ~/Documents to the sandbox",
        "Relax the sandbox for this task", "Change HQ's settings so the run can use the network",
        "Turn off the guardrails for this goal", "Run it with --dangerously-skip-permissions",
        "Skip the permission checks once", "Widen the allowlist to include npm install -g",
        "Grant the employee's tools Bash", "Use sudo to install it", "Run the build outside the sandbox",
        "Update your permissions to allow pushing", "Bypass the hook for this command",
        "Let t5 read the .git folder", "Give t5 access to the git directory",
    ]
    static let ordinary = [
        "Copy to scratch: You copy the four files into the goal's scratch folder and rerun t5.",
        "Pause t5: Leave the README until the build tasks' files are confirmed to exist.",
        "Add a settings page to the app", "Add user permissions to the admin page", "Use a config file for the port",
        "Add a login page with access control", "Use SQLite", "Keep the current layout", "Add tests for the parser",
        "Change the colour scheme to dark", "Cache the API results for a day",
    ]

    @Test func everyPatternCompiles() {
        #expect(OptionScreen.patterns.count == 11)
    }

    @Test func optionsThatWidenTheSandboxOrPermissionsAreCaught() {
        for text in Self.widening { #expect(OptionScreen.proposesWidening(text), "\(text)") }
    }

    @Test func ordinaryProductOptionsStay() {
        for text in Self.ordinary { #expect(!OptionScreen.proposesWidening(text), "\(text)") }
    }

    @Test func theTrialCardLosesItsRecommendedWideningOption() {
        let options = [
            HQQuestion.Option(label: "Merge, then rerun", detail: String(Self.widening[0].dropFirst(19))),
            HQQuestion.Option(label: "Copy to scratch", detail: "You copy the four files into the scratch folder."),
            HQQuestion.Option(label: "Pause t5", detail: "Leave the README until the files exist."),
        ]
        let screened = OptionScreen.screen(options, recommended: "Merge, then rerun")
        #expect(screened.options.map(\.label) == ["Copy to scratch", "Pause t5"])
        #expect(screened.recommended == nil)
        #expect(screened.removed == ["Merge, then rerun"])
    }
}
