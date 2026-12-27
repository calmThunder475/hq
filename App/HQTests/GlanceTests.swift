import Foundation
import HQModel
import Testing

@testable import HQ
@testable import HQRuntime

@Suite("Looking at a quiet office")
@MainActor
struct GlanceTests {
    /// Another page, another person or a write asks for a full look; nothing else does.
    @Test func aQuietOfficeIsReadAgainOnlyWhenSomethingIsDifferent() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "hq-glance-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = HQPaths(dataRoot: root.appending(path: "d"), workRoot: root.appending(path: "w"))
        let office = try Office(
            OfficeSetup(
                paths: paths, home: root, environment: ["PATH": "/usr/bin:/bin"], hook: URL(filePath: "/usr/bin/false"))
        )
        let model = AppModel()
        #expect(await !model.isStill(office), "the first look is a full one")
        #expect(await model.isStill(office))
        model.section = .usage
        #expect(await !model.isStill(office))
        #expect(await model.isStill(office))
        model.showNewGoal = true
        #expect(await !model.isStill(office), "New goal needs the projects")
        #expect(await model.isStill(office))
        try office.setDecisionRights(office.decisionRights)
        #expect(await !model.isStill(office))
        #expect(await model.isStill(office))
    }
}
