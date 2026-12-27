import Foundation
import Testing

@testable import HQModel

@Suite("Night shift and drills")
struct NightShiftTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(
            Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    @Test func aNightBelongsToTheDayItsShiftBegan() throws {
        var shift = NightShift()
        #expect(shift.night(at: try at(24, 2), Self.calendar) == nil, "off until the owner turns it on")
        shift.isOn = true
        #expect(shift.night(at: try at(24, 2), Self.calendar)?.description == "2026-12-24")
        #expect(shift.night(at: try at(24, 7), Self.calendar) == nil)
        shift.start = 22 * 60
        #expect(shift.night(at: try at(24, 22), Self.calendar)?.description == "2026-12-24")
        #expect(shift.night(at: try at(25, 6, 59), Self.calendar)?.description == "2026-12-24")
        #expect(shift.night(at: try at(25, 12), Self.calendar) == nil)
        let first = Night(try at(31, 23), Self.calendar)
        #expect(Night(try at(24, 0), Self.calendar) - first == -7)
        #expect(try JSONDecoder().decode(Night.self, from: JSONEncoder().encode(first)) == first)
    }

    @Test func aDrillKeepsItsRubricFromTheTrainee() throws {
        let drill = Drill(
            id: "a", title: "Fix it", task: "Fix the bug.", fixture: "## Code\n\nx = 1", rubric: "- 10: ok")
        #expect(Drill(id: "a", markdown: drill.markdown) == drill)
        #expect(!drill.exercise.contains("10: ok") && drill.exercise.contains("x = 1"))
        #expect(Drill(id: "b", markdown: "# Only a title\n\n## Task\n\nDo.") == nil)
    }

    @Test func sourcesNameEachToolsRolesAndSites() {
        let sources = TrainingSources(
            "swift.roles: [mobile-developer]\nswift.domains: [swift.org]\nnode.roles: [mobile-developer, intern]\n"
                + "node.domains: [nodejs.org, swift.org]")
        #expect(sources.tools(for: "mobile-developer") == ["node", "swift"])
        #expect(sources.domains(for: "mobile-developer") == ["nodejs.org", "swift.org"])
        #expect(sources.domains(for: "ceo").isEmpty)
    }
}
