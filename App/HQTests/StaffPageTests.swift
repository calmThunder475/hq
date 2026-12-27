import AppKit
import HQCompany
import HQModel
import SwiftUI
import Testing

@testable import HQ
@testable import HQRuntime

/// A view drawn in a window that never comes on screen, tables and text editors included.
@MainActor
enum Picture {
    static func draw(_ view: some View, _ name: String, _ size: CGSize, dark: Bool = false) async throws
        -> NSBitmapImageRep
    {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: picture)
        window.close()
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(name)-\(dark ? "dark" : "light").png")
        try #require(picture.representation(using: .png, properties: [:])).write(to: file)
        return picture
    }
}

@Suite("Staff window")
@MainActor
struct StaffPageTests {
    static let now = Date(timeIntervalSince1970: 1_782_400_000)

    static var page: StaffPage {
        func person(_ id: String, _ name: String, _ status: StaffPage.Status, _ task: String? = nil)
            -> StaffPage.Person
        {
            let role = id.replacingOccurrences(of: "-2", with: "")
            return StaffPage.Person(
                id: id, role: role, name: name, roleName: role == "tech-lead" ? "Tech lead" : "Backend developer",
                permanent: role == id, brain: "Claude Code · opus", status: status, task: task, cardProblem: nil)
        }
        var page = StaffPage()
        page.groups = [
            .init(
                department: .engineering,
                people: [
                    person("tech-lead", "Tech lead", .free),
                    person("backend-developer", "Priya", .working, "Add the login page"),
                    person("backend-developer-2", "Backend developer 2", .waiting, "Import the old orders"),
                ])
        ]
        page.load = (0..<40).flatMap { step -> [StaffPage.Load] in
            let time = now.addingTimeInterval(-Double(step) * 1500)
            let design = StaffPage.Load(department: .design, time: time, ready: 0, working: 1)
            let build = StaffPage.Load(
                department: .engineering, time: time, ready: (step * 7) % 5, working: 1 + step % 3)
            return step % 3 == 0 ? [design, build] : [build]
        }
        page.workedThisWeek = true
        page.projects = [Project(name: Project.general), Project(name: "Coffee site", priority: .high)]
        return page
    }

    @Test("half hours hold the most at once, oldest first")
    func slices() {
        func load(_ minutes: Double, _ ready: Int, _ working: Int) -> StaffPage.Load {
            .init(
                department: .design, time: Date(timeIntervalSince1970: minutes * 60), ready: ready, working: working)
        }
        let slices = WorkloadPage.slices([load(31, 1, 1), load(3, 0, 1), load(6, 4, 0)], .design)
        #expect(slices.map(\.working) == [1, 1] && slices.map(\.ready) == [4, 1])
        #expect(slices.map(\.start.timeIntervalSince1970) == [0, 1800])
        #expect(WorkloadPage.slices([load(3, 1, 1)], .data).isEmpty)
    }

    @Test("every page is drawn", arguments: [false, true])
    func pages(dark: Bool) async throws {
        let model = AppModel()
        model.staff = Self.page
        let size = CGSize(width: 980, height: 620)
        let people = StaffPeople(model: model, chosen: "backend-developer-2").background(Theme.surface)
        _ = try await Picture.draw(people, "staff-people", size, dark: dark)
        let load = WorkloadPage(page: Self.page, setPriority: { _, _ in }, now: Self.now).background(Theme.surface)
        _ = try await Picture.draw(load, "staff-workload", size, dark: dark)
        let sheet = NewGoalSheet(model: model).background(Theme.surface)
        _ = try await Picture.draw(sheet, "new-goal", CGSize(width: 500, height: 360), dark: dark)
    }
}
