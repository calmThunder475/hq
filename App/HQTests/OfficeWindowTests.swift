import AppKit
import HQBuilding
import HQScene
import SwiftUI
import Testing

@testable import HQ

/// The Office page in a real window: it draws, it rests, and the hall's own keys and clicks work.
/// While the screen is locked no window is visible, and the hall rightly draws nothing, so these wait for an unlocked one.
@Suite("Office window", .serialized, .enabled("the Mac's screen is locked") { !screenIsLocked() })
@MainActor
struct OfficeWindowTests: OfficeInAWindow {
    @Test("a quiet office stops drawing, and wakes for the owner")
    func rests() async throws {
        let (window, canvas) = try await open(quietModel())
        defer { window.close() }
        // The camera and the first poses settle; then nothing is drawn.
        var before = -1
        for _ in 0..<40 where before != canvas.drawn {
            before = canvas.drawn
            try await Task.sleep(for: .milliseconds(500))
        }
        let resting = canvas.drawn
        try await Task.sleep(for: .seconds(2))
        #expect(canvas.drawn - resting <= 2)
        try press("v", code: 9, in: canvas)
        try await Task.sleep(for: .seconds(1))
        #expect(canvas.drawn > resting + 20)
    }

    @Test("behind other windows a new view gets one picture, and news alone none")
    func oneNewPictureInTheBackground() async throws {
        let model = quietModel(), hall = model.hall
        let (window, canvas) = try await open(model)
        defer { window.close() }
        window.orderOut(nil)
        try await Task.sleep(for: .seconds(1.5))
        #expect(!window.occlusionState.contains(.visible))
        let before = canvas.drawn
        hall.show(.walk)
        try await Task.sleep(for: .seconds(1.5))
        #expect(canvas.drawn == before + 1, "\(canvas.drawn - before) pictures")
        #expect(hall.stage?.camera.isMoving == false, "and it shows where the view ends")
        model.showOffice()
        try await Task.sleep(for: .seconds(1))
        #expect(canvas.drawn == before + 1)
    }

    @Test("V, B, Tab and Esc work in the hall, and a click opens the card of whoever is there")
    func keysAndClicks() async throws {
        let model = quietModel(), hall = model.hall
        let (window, canvas) = try await open(model)
        defer { window.close() }
        try press("v", code: 9, in: canvas)
        #expect(hall.view == .walk)
        try press("b", code: 11, in: canvas)
        #expect(!hall.showsBadges)
        try press("\u{1B}", code: 53, in: canvas)
        #expect(hall.view == .overview && hall.selected == nil)
        try press("\t", code: 48, in: canvas)
        #expect(hall.aimed != nil)
        try press("\r", code: 36, in: canvas)
        #expect(hall.aimed == nil && hall.stage?.camera.isHome == false)
        try press("\u{1B}", code: 53, in: canvas)
        #expect(hall.selected == nil)
        try await Task.sleep(for: .seconds(1.5))
        let stage = try #require(hall.stage)
        let place = try #require(stage.place(of: "ui_ux_designer"))
        let point = try #require(stage.camera.lens.project(place, canvas.bounds.size)).point
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(
                NSEvent.mouseEvent(
                    with: kind, location: canvas.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if kind == .leftMouseDown { canvas.mouseDown(with: event) } else { canvas.mouseUp(with: event) }
        }
        #expect(hall.selected == "ui_ux_designer")
        var paused: [String] = []
        hall.onPause = { paused.append($0) }
        try press(" ", code: 49, in: canvas)
        #expect(paused == ["ui_ux_designer"], "Space is for the chosen one")
    }
}
