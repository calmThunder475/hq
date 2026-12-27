import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQCanary
@testable import HQRuntime

/// The screens of owner changes 19 and 20.
@Suite("Brains, as the owner sees them")
@MainActor
struct BrainViewsTests {
    static func line(_ brain: Brain, _ state: BrainLine.State) -> BrainLine {
        var line = BrainLine(brain, state)
        line.version = "1.2.3"
        return line
    }

    @Test func eachStateHasItsWordsAndOneButton() {
        func said(_ state: BrainLine.State) -> [String] {
            let line = Self.line(.codex, state)
            return [line.words, BrainWords.button(line)]
        }
        #expect(said(.off) == ["Off, not on this Mac", "Turn on…"])
        #expect(said(.notInstalled) == ["Not installed", "Install…"])
        #expect(said(.notSignedIn) == ["Not signed in", "Sign in…"])
        #expect(said(.testing) == ["Self-test…", "Cancel"])
        #expect(said(.ready) == ["Ready", "Sign out"])
        #expect(said(.failed("It could reach the internet.", fix: .test)).last == "Run self-test")
        #expect(said(.failed("npm is missing.", fix: .getNode)) == ["Failed: npm is missing.", "Get Node…"])
    }

    /// Off and not installed only open a sheet: nothing is turned on or installed by the row's button.
    @Test func theFirstPressOnlyAsks() {
        let model = AppModel()
        model.press(Self.line(.codex, .off))
        #expect(model.brainSheet == .turnOn(.codex))
        model.press(Self.line(.gemini, .notInstalled))
        #expect(model.brainSheet == .install(.gemini))
        #expect(BrainWords.provider(.gemini)?.contains("personal accounts") == true)
        #expect(BrainInstall(.gemini, from: .npm).command == "npm install -g @google/gemini-cli")
    }

    @Test func onlyReadyBrainsCanBePickedAndReviewersHaveNoChoice() throws {
        var person = try #require(StaffPageTests.page.groups.first?.people.last)
        func choice(_ brains: [Brain]) -> BrainChoice { BrainChoice(person: person, brains: brains) { _ in } }
        #expect(choice([.claudeCode]).choices == [.claudeCode])
        #expect(choice([.claudeCode, .codex]).choices == [.claudeCode, .codex])
        person.works = .gemini
        #expect(choice([.claudeCode, .codex]).choices.last == .gemini, "what it has is shown, as not ready")
        person.works = .claudeCode
        person.brainLock = "A reviewer stays on Claude Code."
        #expect(choice([.claudeCode, .codex]).choices == [.claudeCode])
        #expect(choice([.claudeCode, .codex]).note == "A reviewer stays on Claude Code.")
    }

    /// The words at first launch say what is lost without Claude Code, and nothing offers a second account.
    @Test func theFirstLaunchWordsArePlain() {
        #expect(BrainWords.leads(.claudeCode).hasPrefix("The CEO and the reviewers stay on Claude Code"))
        let codex = BrainWords.leads(.codex)
        #expect(codex.contains("only read") && codex.contains("can't change a file or run a command"))
        #expect(codex.contains("web") && BrainWords.fallback.contains("one account for each service"))
        #expect(BrainWords.button(Self.line(.claudeCode, .ready)) == "Turn off", "HQ never signs Claude Code out")
        #expect(BrainWords.button(Self.line(.local, .failed("x", fix: .getRunner))) == "Get Ollama…")
        #expect(BrainWords.plan(.local).contains("slower and less capable"))
        #expect(BrainWords.account(.local).contains("HQ downloads nothing"))
    }

    @Test func aBannerAboutTheMainBrainOpensYourBrains() {
        let model = AppModel()
        model.perform(.openBrains)
        #expect(model.brainStep == .order && model.showReadiness)
    }

    @Test func pictures() async throws {
        let model = AppModel()
        var failed = Self.line(.gemini, .failed("the installer stopped with an error (243).", fix: .install))
        failed.said = "npm error code EACCES\nnpm error syscall mkdir\nnpm error path /usr/local/lib/node_modules"
        var ready = Self.line(.codex, .ready)
        ready.tested = [
            .init(.works, true, "It can work in its own folder."),
            .init(.homeFolder, true, "It couldn't read your home folder."),
            .init(.outside, true, "It couldn't write outside its folder."),
            .init(.internet, true, "It couldn't reach the internet."),
        ]
        model.brains = [Self.line(.claudeCode, .ready), ready, failed, BrainLine(.local, .off)]
        let friend = AppModel()
        friend.brains = [Self.line(.codex, .notSignedIn), Self.line(.claudeCode, .ready)]
        friend.brains += [BrainLine(.gemini, .off), BrainLine(.local, .off)]
        for dark in [false, true] {
            _ = try await Picture.draw(
                Form { BrainsSection(model: model) }.formStyle(.grouped), "settings-brains",
                CGSize(width: 560, height: 620), dark: dark)
            _ = try await Picture.draw(
                BrainsStep(model: friend, step: .main).background(Theme.surface), "brains-step-main",
                CGSize(width: 560, height: 420), dark: dark)
            _ = try await Picture.draw(
                BrainsStep(model: friend, step: .order).background(Theme.surface), "brains-step-order",
                CGSize(width: 560, height: 520), dark: dark)
            _ = try await Picture.draw(
                TurnOnBrain(brain: .gemini, model: model).background(Theme.surfaceRaised), "brain-turn-on",
                CGSize(width: 480, height: 420), dark: dark)
            _ = try await Picture.draw(
                InstallBrain(brain: .codex, model: model).background(Theme.surfaceRaised), "brain-install",
                CGSize(width: 480, height: 280), dark: dark)
        }
    }
}
