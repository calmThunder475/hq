import AppKit
import HQBuilding
import HQScene
import SwiftUI
import Testing

@testable import HQ

/// Owner change 14 in the app: saved views, the list of places, the map, and pictures of all of it.
@Suite("Moving about", .serialized)
@MainActor
struct OfficeMovesTests {
    @Test("preferences from before the change keep every choice")
    func olderPreferences() throws {
        let old = Data(
            #"{"evening":1200,"morning":420,"sound":false,"celebration":true,"ownerFigure":true}"#
                .utf8)
        let read = try JSONDecoder().decode(OfficePreferences.self, from: old)
        #expect(read.evening == 1200 && !read.sound && read.ownerFigure && !read.comfort && !read.knowsMoves)
        #expect(read.pace == 1 && !read.invertsLook && read.looksByMouse)
    }

    @Test("Settings says how fast that is")
    func speeds() {
        var preferences = OfficePreferences()
        #expect(
            OfficeSettings.speeds(preferences)
                == "Walking 2.5 m/s, 5 with Shift. Flying 8 m/s, 20 with Shift.")
        (preferences.pace, preferences.comfort) = (2, true)
        #expect(OfficeSettings.speeds(preferences).hasPrefix("Walking 2.8 m/s"))
    }

    @Test("a click on the map is the place it shows", arguments: [0.0, -10.97])
    func map(front: Double) {
        for spot in Building.opening().destinations().map(\.spot) {
            let back = spot.deck == .roof ? Wing.terrace.far : FloorPlan.long
            let map = MiniMap.Map(front: front, back: back, size: MiniMap.size)
            let place = spot.point, point = map.point(place)
            #expect(CGRect(origin: .zero, size: MiniMap.size).contains(point))
            #expect(map.place(point).distance(to: place) < 1e-9)
        }
    }

    @Test("every place is in Go to, saved views come first, and the pictures")
    func placesAndPictures() async throws {
        let pages = OfficePageTests(), model = try await pages.model(OfficePageTests.busy(OfficePageTests.date(10)))
        let hall = model.hall, stage = try #require(hall.stage)
        (model.preferences.knowsMoves, model.savedViews) = (false, [])
        model.listenToMoves()
        for _ in 0..<60 { stage.step(1.0 / 20) }
        let all = GoToPanel.rows(model, search: "")
        #expect(all.count == hall.destinations.count && Set(all.map(\.name)).count == all.count)
        #expect(GoToPanel.rows(model, search: "libr").map(\.name) == ["Library"])
        #expect(!hall.showsHelp)
        hall.show(.walk)
        #expect(hall.showsHelp && model.preferences.knowsMoves)
        try await pages.save(model, "moves-help")
        hall.goBack()
        #expect(!hall.showsHelp && hall.view == .walk)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        hall.showsMap = true
        for id in [
            "zone-build", "meeting", "server", "training", "library", "floor-1", "lift", "worker-tech_lead", "zone-hub",
        ] {
            let place = try #require(hall.destinations.first { $0.id == id })
            hall.go(to: place)
            // The way is found beside the main thread; without a moment for it the picture fades there.
            try await Task.sleep(for: .milliseconds(60))
            for _ in 0..<150 { stage.step(1.0 / 30) }
            #expect(stage.camera.position.point.distance(to: place.spot.point) < 0.75)
            try await pages.save(model, "moves-walk-\(id)")
        }
        model.saveView(named: " Hub ")
        #expect(model.savedViews.map(\.name) == ["Hub"] && GoToPanel.rows(model, search: "").first?.name == "Hub")
        hall.show(.fly)
        for _ in 0..<60 { stage.step(1.0 / 30) }
        hall.showsGoTo = true
        try await pages.save(model, "moves-fly-goto")
        (hall.showsGoTo, hall.showsState) = (false, true)
        try await pages.save(model, "moves-state")
        hall.showsState = false
        let settings = NSHostingView(rootView: OfficeSettings(model: model))
        settings.frame = CGRect(origin: .zero, size: settings.fittingSize)
        settings.layoutSubtreeIfNeeded()
        let drawn = try #require(settings.bitmapImageRepForCachingDisplay(in: settings.bounds))
        settings.cacheDisplay(in: settings.bounds, to: drawn)
        try #require(drawn.representation(using: .png, properties: [:])).write(
            to: FileManager.default.temporaryDirectory.appending(path: "hq-snapshots/settings-office.png"))
        hall.goHome()
        for _ in 0..<60 { stage.step(1.0 / 30) }
        try await pages.save(model, "moves-overview")
    }

    /// The layer over the picture is empty where nothing is shown, so clicks and drags still reach the hall.
    @Test("clicks go through to the hall, but not through the map")
    func clicksReachTheHall() async throws {
        let model = try await OfficePageTests().model(OfficeScene())
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1000, height: 720), styleMask: [.borderless], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: OfficeView(model: model))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        for point in [CGPoint(x: 500, y: 360), CGPoint(x: 60, y: 200), CGPoint(x: 500, y: 640)] {
            #expect(host.hitTest(point) is HallCanvas, "\(point)")
        }
        model.hall.showsMap = true
        try await Task.sleep(for: .milliseconds(300))
        // From the window's bottom left corner.
        let isMap = !(host.hitTest(CGPoint(x: 100, y: 180)) is HallCanvas)
        #expect(isMap)
        #expect(host.hitTest(CGPoint(x: 500, y: 360)) is HallCanvas)
    }
}
