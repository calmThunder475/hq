import AppKit
import Foundation
import HQBuilding
import HQRuntime
import HQScene
import SwiftUI
import Testing

@testable import HQ

/// The Office page with made-up news: what lies over the picture, the words, and where clicks lead.
@Suite("Office page", .serialized)
@MainActor
struct OfficePageTests {
    static let size = CGSize(width: 1280, height: 860)

    static func busy(_ now: Date) -> OfficeScene {
        var scene = OfficeScene()
        func job(_ worker: String, _ state: OfficeScene.Job.State) {
            let task = "t\(scene.jobs.count)"
            scene.jobs.append(
                .init(
                    goal: "g", task: task, title: "Build the menu page", worker: worker, state: state, since: now))
            guard state == .working else { return }
            scene.runs.append(
                .init(
                    id: "r-\(task)", goal: "g", task: task, worker: worker, activity: .typing, heard: now,
                    toolRunning: true, status: .running))
        }
        for worker in ["tech_lead", "frontend_developer", "ui_ux_designer", "ceo"] { job(worker, .working) }
        job("product_manager", .waiting)
        job("devops_engineer", .waiting)
        job("security_engineer", .stuck)
        job("marketing_manager", .stuck)
        job("strategy", .asleep)
        scene.parcels = [
            .init(id: "a1", kind: .heldCall, goal: "g", worker: "product_manager", title: "npm install"),
            .init(id: "a2", kind: .question, goal: "g", worker: "devops_engineer", title: "Which port?"),
            .init(id: "g2", kind: .report, goal: "g2", worker: "ceo", title: "Coffee shop"),
        ]
        scene.shipped = [.init(id: "g0", title: "First goal", date: now, workers: ["ceo"])]
        return scene
    }

    static func date(_ hour: Int) throws -> Date {
        try #require(Calendar.current.date(bySettingHour: hour, minute: 10, second: 0, of: Date()))
    }

    func model(_ scene: OfficeScene) async throws -> AppModel {
        let model = AppModel()
        model.scene = scene
        model.building = .opening()
        model.showOffice()
        await model.hall.load(from: AppModel.hallFolder, opensOnBalcony: false)
        #expect(model.hall.state == .ready)
        #expect(model.hall.missing.isEmpty)
        return model
    }

    /// The picture and what SwiftUI puts over it, as one image in the temporary folder.
    func save(_ model: AppModel, _ name: String) async throws {
        let painter = try #require(model.hall.painter)
        let picture = try #require(
            try await painter.picture(Int(Self.size.width) * 2, Int(Self.size.height) * 2))
        let page = ZStack(alignment: .topTrailing) {
            Image(decorative: picture, scale: 2)
            OfficeOverlay(model: model)
            OfficeMoves(model: model)
            if let worker = model.hall.selected.flatMap({ model.building?.workers[$0] }) {
                EmployeeInspector(model: model, worker: worker)
            }
        }
        let renderer = ImageRenderer(content: page.frame(width: Self.size.width, height: Self.size.height))
        renderer.scale = 1.5
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let image = try #require(renderer.cgImage)
        try NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])?
            .write(to: folder.appending(path: name + ".jpg"))
        print("SNAPSHOT", folder.appending(path: name + ".jpg").path)
    }

    @Test("the hall opens with its badges, marks and card, by day and by night", arguments: [11, 22])
    func pictures(hour: Int) async throws {
        let now = try Self.date(hour), model = try await model(Self.busy(now))
        let stage = try #require(model.hall.stage), building = try #require(model.building)
        _ = stage.show(Self.busy(now), building: building, settings: .init(reducesMotion: true), now: now)
        stage.showBoards(model.boards)
        for _ in 0..<40 { stage.step(1.0 / 20) }
        try await save(model, "office-\(hour)")
        model.hall.showsBadges = false
        model.hall.choose("devops_engineer")
        for _ in 0..<40 { stage.step(1.0 / 20) }
        try await save(model, "office-\(hour)-card")
    }

    @Test("everyone has their own face beside their name")
    func faces() async throws {
        let model = try await model(Self.busy(try Self.date(11)))
        let call = PendingApproval(
            id: "a1", goal: "g1", task: "t1", role: "devops-engineer", tool: "Bash", summary: "npm install",
            pattern: nil, domains: [], createdAt: Date())
        let view = VStack(alignment: .leading, spacing: 0) {
            ApprovalRow(approval: call) { _ in }.padding(.horizontal, 16).background(Theme.needsYouRow)
            MeetingDetail(
                meeting: MeetingViewTests.meeting(2, "Which storage?", .waiting), parts: MeetingViewTests.parts,
                names: { Roster[Roster.key($0)]?.label ?? $0 }, send: { _ in }, openInbox: {})
        }
        .background(Theme.surface).environment(model)
        // The first picture asks for the faces, the second has them.
        for _ in 0..<2 { _ = try await Picture.draw(view, "faces", CGSize(width: 620, height: 700)) }
        for role in ["devops-engineer", "tech-lead", "frontend-developer"] {
            let worker = try #require(model.building?.workers[Roster.key(role)])
            #expect(model.hall.portrait(of: worker) != nil)
        }
        #expect(model.hall.portrait(of: Worker(role: "writer")) == nil, "only the faces that are shown are drawn")
    }

    @Test("no badge covers another, or a department's name, in the approved overview")
    func badgesStandApart() async throws {
        let model = try await model(OfficeScene()), stage = try #require(model.hall.stage)
        let lens = stage.camera.lens
        let boxes = stage.badges().compactMap { item in
            lens.project(item.place, Self.size).map {
                CGRect(x: $0.point.x - 34, y: $0.point.y - 18, width: 68, height: 36)
            }
        }
        #expect(boxes.count == 9)
        for (index, box) in boxes.enumerated() {
            #expect(CGRect(origin: .zero, size: Self.size).contains(box))
            for other in boxes.dropFirst(index + 1) { #expect(!box.intersects(other)) }
        }
    }

    @Test("a parcel opens its card, a report and a card on the wall open the Report")
    func clicksLeadSomewhere() async throws {
        let model = AppModel()
        model.open(OwnerItem(id: "a1", kind: .heldCall, goal: "g", role: "qa-engineer", title: "npm install"))
        #expect(model.section == .inbox && model.inboxFocus == "a1")
        model.open(OwnerItem(id: "g2", kind: .report, goal: "g2", role: "ceo", title: "Coffee shop"))
        #expect(model.section == .reports && model.reportShown == "g2")
        model.section = .office
        model.open(.card("g0"))
        #expect(model.section == .reports && model.reportShown == "g0")
    }

    @Test("the hub's screens say when nothing runs, when work is paused and when usage can't be read")
    func boards() {
        let model = AppModel()
        #expect(model.boards.map(\.caption) == ["No goals yet", "Nothing running", "tool calls so far"])
        #expect(model.boards.map(\.number) == ["0", "0", "0"])
        model.usageUnreadable = true
        #expect(model.boards[2].caption == "Couldn't read usage")
    }

    @Test("every state has a word and a symbol of its own")
    func words() {
        let marks: [Doing.Mark] = [.waiting, .stuck, .asleep, .unknown]
        let all = marks.map { OfficeWords.status(Doing(.desk, .still, mark: $0)) }
        #expect(Set(all.map(\.word)).count == marks.count && Set(all.map(\.symbol)).count == marks.count)
        let building = Building.opening()
        let badge = ZoneBadge(id: "build", busy: 4, waiting: 1)
        let line = OfficeWords.summary(badge, in: building)
        #expect(line == "Engineering, build and DevOps, 3 working, 1 waiting for you")
        #expect(Set(building.staffedZones.map { OfficeWords.symbol(of: $0, in: building) }).count == 9)
    }

    @Test("Settings → Office is kept, and sound and celebration are separate")
    func preferences() throws {
        let suite = "local.hq.test.\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(OfficePreferences(from: defaults) == OfficePreferences())
        #expect(!OfficePreferences().ownerFigure)
        var chosen = OfficePreferences()
        chosen.sound = false
        chosen.evening = 20 * 60 + 15
        chosen.save(to: defaults)
        let read = OfficePreferences(from: defaults)
        #expect(read == chosen && read.celebration && !read.sound)
    }
}
