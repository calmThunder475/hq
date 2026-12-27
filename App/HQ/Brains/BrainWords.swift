import Foundation
import HQModel
import HQRuntime

/// What HQ says about each brain, in one place.
enum BrainWords {
    static func button(_ line: BrainLine) -> String {
        switch line.state {
        case .off: "Turn on…"
        case .notInstalled, .failed(_, .install): "Install…"
        case .notSignedIn: "Sign in…"
        case .installing, .signingIn, .testing: "Cancel"
        case .ready, .failed(_, .signOut): signsOut(line.brain) ? "Sign out" : "Turn off"
        case .failed(_, .test): "Run self-test"
        case .failed(_, .getNode): "Get Node…"
        case .failed(_, .getHomebrew): "Get Homebrew…"
        case .failed(_, .getRunner): "Get Ollama…"
        }
    }

    /// Claude Code stays signed in for the owner's own work, and a local model has no account.
    static func signsOut(_ brain: Brain) -> Bool { brain == .codex || brain == .gemini }

    static let runnerLink = URL(string: "https://ollama.com/download")

    static func can(_ brain: Brain) -> String {
        if brain == .local {
            return "It can read and change files in its task's folder; HQ does that for it, step by step. It can't run "
                + "commands, and it has no internet."
        }
        return brain == .gemini
            ? "It can read and change files in its task's folder. It can't run commands, and it has no internet."
            : "It can change files and run commands in its own sandbox, inside its task's folder. It has no internet, "
                + "and nobody can approve anything in the middle of a run."
    }

    static func account(_ brain: Brain) -> String {
        brain == .local
            ? "It is free and needs no account. You install a runner for it yourself, such as Ollama, with a model "
                + "that can use tools. HQ downloads nothing."
            : "It uses your \(brain.account) account. You sign in on \(brain.account)'s own page; HQ never sees your "
                + "password."
    }

    static func plan(_ brain: Brain) -> String {
        brain == .local
            ? "It is slower and less capable than the others, so it suits small tasks and waiting times."
            : "Its usage and its limits are your \(brain.account) plan's, not Claude's."
    }

    /// What the owner should know about the provider before they say yes.
    static func provider(_ brain: Brain) -> String? {
        guard brain == .gemini else { return nil }
        return "Google stopped Gemini CLI for personal accounts in June 2026, Google AI Pro and Ultra included. "
            + "It works with a work or school account that has Gemini Code Assist Standard or Enterprise. HQ never "
            + "uses a paid API key instead."
    }

    static func signedOut(_ brain: Brain) -> String {
        brain == .gemini
            ? "Gemini is off in HQ. To remove the Google sign-in from this Mac too, run gemini in Terminal and type "
                + "/auth signout."
            : "Signed out of \(brain.title), and it is off. Its tasks go to the next brain."
    }

    /// Who can plan and review, said plainly.
    static func leads(_ main: Brain) -> String {
        guard main != .claudeCode else {
            return "The CEO and the reviewers stay on Claude Code, because only its steps can be checked by HQ before "
                + "they happen."
        }
        return "HQ can check every step of Claude Code before it happens. It can't do that for \(main.title), so there "
            + "the CEO and the reviewers only read: they plan, review and comment, and can't change a file or run a "
            + "command. Everyone else works inside \(main.title)'s own sandbox. Nobody can look things up on the web, "
            + "and nobody trains at night, without Claude Code."
    }

    static let fallback =
        "When a plan is used up, the CEO gives its tasks to the next Ready brain. New tasks go back to the main one "
        + "after the reset. HQ uses one account for each service and never pays to go on."
}
