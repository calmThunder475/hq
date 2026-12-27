import AppKit
import HQRuntime
import SwiftUI

/// What a banner's button does, the controls that work from anywhere, and the diagnostics.
extension AppModel {
    func emergencyStop() {
        guard let office else { return }
        Task {
            do {
                let ended = try await office.emergencyStop()
                announce("Emergency stop: every task paused, every grant revoked, \(ended) runs ended.")
            } catch {
                notice = "Emergency stop failed: \(error)"
            }
            await pull(office)
        }
    }

    func pauseEveryone() {
        guard let office else { return }
        Task {
            do {
                try await office.pauseEveryone()
                announce("Everyone is paused. Grants are kept.")
            } catch {
                notice = "Pause everyone failed: \(error)"
            }
            await pull(office)
        }
    }

    func restartListener() {
        guard let office else { return }
        Task {
            await office.restartListener()
            await pull(office)
        }
    }

    /// The banner's Find Claude Code: the owner picks the `claude` file; it's kept as the Settings override.
    func findClaude() {
        let panel = NSOpenPanel()
        panel.message = "Choose the claude command (for example ~/.local/bin/claude)."
        panel.prompt = "Use this Claude Code"
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let url = panel.url, let office else { return }
        defaults.set(url.path, forKey: Self.claudePathKey)
        Task {
            await office.useCLI(url)
            await pull(office)
        }
    }

    func perform(_ fix: Banner.Fix) {
        switch fix {
        case .restartListener: restartListener()
        case .runCanary: break  // Its banner carries SelfTestControl, which asks first.
        case .retryStore: Task { await recheck() }
        case .findClaude: findClaude()
        case .openBrains: (brainStep, showReadiness) = (.order, true)
        case .workAnyway: act("That didn't work", done: "New work starts again.") { try await $0.workAnyway() }
        }
    }

    /// Help → Copy diagnostics: a redacted bundle (versions, the readiness lines, banners, recent log lines).
    func copyDiagnostics() {
        guard let office else { return }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Task {
            do {
                let bundle = try await office.diagnostics(appVersion: version)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(bundle, forType: .string)
                announce("Diagnostics copied. Secrets are redacted and your home folder is written as ~.")
            } catch {
                notice = "Diagnostics couldn't be gathered: \(error)"
            }
        }
    }
}
