import AppKit
import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQCompany
@testable import HQRuntime

@Suite("Training in the app")
@MainActor
struct TrainingViewsTests {
    static let now = Date(timeIntervalSince1970: 1_782_400_000)

    static func session(_ id: Int64, _ role: String, learned: String, before: String? = nil) throws -> TrainingSession {
        let json: [String: Any?] = [
            "id": id, "employeeId": role, "role": role, "night": 20_000, "state": "done", "startedAt": 0,
            "finishedAt": 1, "learnedJson": "[\"\(learned)\"]", "notesBeforeJson": before,
            "notesAfterJson": before == nil ? nil : "[\"one\"]", "notesReverted": false,
        ]
        let data = try JSONSerialization.data(withJSONObject: json.compactMapValues { $0 })
        return try JSONDecoder().decode(TrainingSession.self, from: data)
    }

    static func report() throws -> TrainingReport {
        func score(_ session: Int64, _ role: String, _ title: String, _ score: Double) -> DrillScore {
            DrillScore(
                sessionId: session, employeeId: role, drill: title, title: title, score: score,
                why: "Found the cause, but wrote no test for it.", createdAt: now)
        }
        var card = CardProposal(
            sessionId: 1, role: "backend-developer", target: .card, before: "- Tests cover the main case.",
            after: "- Tests cover the main case, an empty input and one that is too long.",
            why: "Two exercises missed the empty case.", createdAt: now)
        card.id = 1
        var book = CardProposal(
            sessionId: 2, role: "qa-engineer", target: .handbook, before: "",
            after: "- Say what you didn't check.", why: "It saves the next person from guessing.", createdAt: now)
        book.id = 2
        return TrainingReport(
            id: "training-2026-12-28", since: nil, until: now,
            lines: [
                .init(
                    session: try session(1, "backend-developer", learned: "Node 26 is out", before: #"["a","b"]"#),
                    name: "Priya",
                    scores: [
                        score(1, "backend-developer", "Find the bug in a date range", 9),
                        score(1, "backend-developer", "Close a hole", 7),
                    ]),
                .init(
                    session: try session(2, "qa-engineer", learned: "Ask about the connection first"),
                    name: "QA engineer", scores: [score(2, "qa-engineer", "Judge a test that fails sometimes", 8)]),
            ], proposals: [card, book], byCEO: [], newDrills: [],
            nights: [TrainingNight(night: Night(day: 1), planned: 3, short: .budget)],
            overdue: 2)
    }

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let report = try Self.report()
        for open in [false, true] {
            let card = ScrollView {
                TrainingReportCard(report: report, opensAll: open).padding(.horizontal, 16).background(
                    Theme.needsYouRow)
            }.background(Theme.surface)
            _ = try await Picture.draw(
                card, "training-report\(open ? "-open" : "")", CGSize(width: 760, height: open ? 820 : 460), dark: dark)
        }
        _ = try await Picture.draw(
            TrainingSettings(model: AppModel()), "training-settings", CGSize(width: 560, height: 420), dark: dark)
        func person(_ scores: [Double]) -> StaffPage.Person {
            StaffPage.Person(
                id: "qa-engineer", role: "qa-engineer", name: "QA", roleName: "QA engineer", permanent: true, brain: "",
                status: .free, task: nil, cardProblem: nil, scores: scores)
        }
        let levels = VStack(alignment: .leading) {
            LevelLine(person: person([]))
            LevelLine(person: person([4, 5, 7, 6, 6.5, 8, 7, 9, 8.5, 9]))
        }.padding().background(Theme.surface)
        _ = try await Picture.draw(levels, "training-level", CGSize(width: 480, height: 110), dark: dark)
    }

    @Test func theReportSaysWhyItIsBehind() throws {
        #expect(try Self.report().behind?.hasPrefix("2 people are behind: 1 night reached training's tenth") == true)
        #expect(StaffWords.role("seo-specialist") == "SEO specialist")
    }
}
