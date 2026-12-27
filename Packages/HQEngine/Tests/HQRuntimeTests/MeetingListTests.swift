import Foundation
import GRDB
import HQModel
import HQStore
import Testing

@testable import HQOrchestrator
@testable import HQRuntime

@Suite("The Meetings page")
struct MeetingListTests {
    static let notes = """
        # Decision meeting: Which storage?

        ## Brief

        Question: Which storage?
        Option A: SQLite

        Attendees: tech-lead, qa-engineer

        ## Positions

        ### tech-lead
        A.
        ### Pros
        It's there already.

        ```hq-round
        {"option": "A"}
        ```

        ### qa-engineer
        B.

        ```swift
        let kept = true
        ```

        ## Round 1

        ### The owner adds
        What about cost?

        ### tech-lead
        Nothing.
        """

    @Test func theNotesReadAsWhoSaidWhat() {
        let parts = MeetingPart.parts(of: Self.notes, attendees: ["tech-lead", "qa-engineer"])
        #expect(parts.map(\.kind) == [.brief, .position, .position, .round(1), .round(1)])
        #expect(parts.map(\.role) == ["ceo", "tech-lead", "qa-engineer", nil, "tech-lead"])
        #expect(parts[0].text == "Question: Which storage?\nOption A: SQLite")
        #expect(parts[1].text == "A.\n### Pros\nIt's there already.", "a heading in someone's words stays theirs")
        #expect(parts[2].text.contains("```swift\nlet kept = true\n```"))
        #expect(parts[3].text == "What about cost?")
    }

    @Test func everyMeetingSaysHowItEnded() async throws {
        let rig = try OfficeRig(), office = rig.office
        let start = Date(timeIntervalSince1970: 1_766_000_000)
        let file = office.setup.paths.dataRoot.appending(path: "g-t1-1.md")
        let later = office.setup.paths.dataRoot.appending(path: "g-t4-1.md")
        for file in [file, later] { try Self.notes.write(to: file, atomically: true, encoding: .utf8) }
        try office.store.write { db in
            try GoalRecord(
                id: "g", title: "Shop", prompt: "x", workspaceKind: .none, state: .running, createdAt: start,
                updatedAt: start
            ).insert(db)
            for id in ["t1", "t2", "t3", "t4"] {
                var task = TaskRecord(
                    goalId: "g",
                    task: PlanTask(
                        id: id, role: "tech-lead", title: "Task \(id)", instructions: "x",
                        doneWhen: [.review("ok")], phase: .build), at: start)
                task.set(id == "t4" ? .working : .done, at: start)
                try task.insert(db)
            }
            func event(_ kind: String, _ task: String, _ after: Double, _ words: [String: JSONValue]) throws {
                var record = EventRecord(
                    timestamp: start + after, kind: kind, payload: JSONValue.object(words).encodedString, goalId: "g",
                    taskId: task)
                try record.insert(db)
            }
            let who: JSONValue = "tech-lead, qa-engineer"
            // As HQ wrote it before the start said the question and the file.
            try event("meeting.started", "t1", 0, ["attendees": who])
            try event("meeting.held", "t1", 10, ["transcript": .string(file.path)])
            try QuestionRecord(
                id: "q1", sessionId: "", goalId: "g", taskId: "t1", question: "Which?", optionsJson: "[]",
                recommended: nil, kind: "decision", createdAt: start + 11
            ).insert(db)
            try event("meeting.started", "t2", 20, ["attendees": who, "question": "Which colour?"])
            try event("meeting.held", "t2", 30, [:])
            var made = DecisionRecord(
                topic: .meeting, goal: "g", task: "t2", question: "Which colour?", choice: "Green", why: "It fits.",
                rule: "goal", at: start + 31)
            try made.insert(db)
            try event("meeting.started", "t3", 40, ["attendees": who, "question": "Cut"])
            try event(
                "meeting.started", "t4", 50, ["attendees": who, "question": "Now", "transcript": .string(later.path)])
        }
        var meetings = try await office.meetings()
        #expect(meetings.map(\.question) == ["Now", "Cut", "Which colour?", "Which storage?"])
        #expect(meetings.map(\.ending) == [.live, .cut, .ceo("Green", why: "It fits."), .waiting])
        #expect(meetings[0].place == "g/t4" && office.transcript(of: meetings[0]).count == 5)
        #expect(office.transcript(of: meetings[1]).isEmpty)

        try await office.addToMeeting(meetings[0], "What about cost?")
        #expect(try office.store.events(goal: "g").last?.kind == "meeting.note")
        try office.store.write { db in
            try db.execute(sql: "UPDATE questions SET state = 'answered', answer = 'A, SQLite'")
        }
        meetings = try await office.meetings()
        #expect(meetings.last?.ending == .owner("A, SQLite"))

        #expect(office.meetingBudget == 150_000)
        try office.setMeetingBudget(75_000)
        #expect(office.meetingBudget == 75_000)
        await rig.tearDown()
    }
}
