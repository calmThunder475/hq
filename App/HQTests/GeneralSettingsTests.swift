import Foundation
import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQOrchestrator
@testable import HQRuntime

@Suite("Settings, General")
@MainActor
struct GeneralSettingsTests {
    /// Trial finding 25a: an old build can be told from a new one.
    @Test func theAppSaysWhenItWasBuiltAndFromWhat() throws {
        let build = BuildInfo.current
        let built = try #require(build.built)
        #expect(abs(built.timeIntervalSinceNow) < 24 * 3600)
        #expect(build.commit?.count == 7)
        #expect(build.line.hasSuffix("from commit \(build.commit ?? "")"))
        #expect(BuildInfo(version: "1", text: "").line == "Build time unknown")
    }

    @Test func pictures() async throws {
        let build = BuildInfo(version: "0.1.0", text: "40d39ef\n1782400000\n")
        for dark in [false, true] {
            _ = try await Picture.draw(
                GeneralSettings(model: AppModel(), build: build), "settings-general", CGSize(width: 560, height: 460),
                dark: dark)
            let plan = try #require(HQModelFixtures.webQuestion())
            _ = try await Picture.draw(
                InboxCards(
                    approvals: [], questions: [plan], plans: [], answer: { _, _ in }, answerQuestion: { _, _ in },
                    approvePlan: { _ in },
                    notices: [
                        OwnerNotice(
                            id: "repair",
                            text:
                                "“Bicycle light comparison” was missing documents an older HQ never saved. HQ saved "
                                + "docs/research.md and docs/brief.md from the team's own words. Done again: t2. "
                                + "Starting afresh: t3.")
                    ]), "inbox-web", CGSize(width: 760, height: 420), dark: dark)
        }
    }
}

enum HQModelFixtures {
    static func webQuestion() -> PendingQuestion? {
        let task = PlanTask(
            id: "t5", role: "market-researcher", title: "Fact-check every claim against its source", instructions: "x",
            doneWhen: [.review("ok")], phase: .test)
        let card = Card.web([task])
        var question = PendingQuestion(
            id: "q", goal: "g", task: "web", text: card.text,
            options: card.options.map { option in option.detail.map { "\(option.label): \($0)" } ?? option.label },
            recommended: card.recommended, kind: card.kind)
        question.goalTitle = "Bicycle light comparison"
        return question
    }
}
