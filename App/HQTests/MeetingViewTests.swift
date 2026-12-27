import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

@Suite("Meetings page", .serialized)
@MainActor
struct MeetingViewTests {
    static func meeting(_ id: Int64, _ question: String, _ ending: MeetingEntry.Ending) -> MeetingEntry {
        MeetingEntry(
            id: id, goal: "g\(id)", goalTitle: "Coffee shop website", task: "t2", taskTitle: "Build the menu page",
            question: question, attendees: ["tech-lead", "frontend-developer"],
            started: Date(timeIntervalSince1970: 1_782_400_000), ending: ending, transcript: nil)
    }
    static let parts = [
        MeetingPart(
            id: 0, kind: .brief, role: "ceo", text: "Question: Which storage?\nOption A: SQLite\nOption B: a file"),
        MeetingPart(
            id: 1, kind: .position, role: "tech-lead", text: "**A.** It's there.\n\n- Pros: safe\n- Cons: none"),
        MeetingPart(id: 2, kind: .position, role: "frontend-developer", text: "**B.** Easier to read."),
        MeetingPart(id: 3, kind: .round(1), role: nil, text: "What about cost?"),
        MeetingPart(id: 4, kind: .round(1), role: "tech-lead", text: "Both are free."),
    ]

    @Test(arguments: [false, true]) func pictures(dark: Bool) async throws {
        let model = AppModel()
        model.meetings.entries = [
            Self.meeting(3, "Which storage should the menu use?", .live),
            Self.meeting(2, "Which colour for the header?", .ceo("Green", why: "It fits the shop.")),
        ]
        (model.meetings.parts, model.meetings.isRead) = (Self.parts, true)
        let size = CGSize(width: 860, height: 560)
        _ = try await Picture.draw(
            MeetingsView(model: model).background(Theme.surface), "meeting-live", size, dark: dark)
        model.meetings.selected = "g2/t2"
        #expect(model.meetings.shown?.id == 2, "the office names a meeting by its goal and task")
        _ = try await Picture.draw(
            MeetingsView(model: model).background(Theme.surface), "meeting-over", size, dark: dark)
    }
}
