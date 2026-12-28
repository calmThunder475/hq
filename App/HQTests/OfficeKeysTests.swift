import AppKit
import HQBuilding
import HQScene
import SwiftUI
import Testing
import simd

@testable import HQ

/// Trial finding 26: the keys move the owner, whatever was open before and however long the office has been at rest.
@Suite("Office keys", .serialized, .enabled("the Mac's screen is locked") { !screenIsLocked() })
@MainActor
struct OfficeKeysTests: OfficeInAWindow {
    private static func send(_ window: NSWindow, _ type: NSEvent.EventType, _ key: String, _ code: UInt16) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                isARepeat: false, keyCode: code))
        window.sendEvent(event)
    }

    /// Holds W the way a keyboard does, to whoever has the keys, and says how far the camera got.
    private func holdW(_ hall: HallModel, _ window: NSWindow, seconds: Double = 0.5) async throws -> Float {
        let stage = try #require(hall.stage), from = stage.camera.lens.eye
        try Self.send(window, .keyDown, "w", 13)
        try await Task.sleep(for: .seconds(seconds))
        try Self.send(window, .keyUp, "w", 13)
        return simd_distance(from, stage.camera.lens.eye)
    }

    @Test(
        "an office at rest wakes for every key, and W moves for as long as it is held",
        arguments: [Camera.View.walk, .fly])
    func keysWakeTheOffice(view: Camera.View) async throws {
        let model = quietModel(), hall = model.hall
        let (window, canvas) = try await open(model)
        defer { window.close() }
        hall.show(view)
        // Until nothing is drawn any more; that is when the owner's keys did nothing.
        var before = -1
        for _ in 0..<40 where before != canvas.drawn {
            before = canvas.drawn
            try await Task.sleep(for: .milliseconds(500))
        }
        #expect(before == canvas.drawn, "it never rests")
        // The same news again leaves it at rest; other news doesn't.
        for _ in 0..<3 {
            model.showOffice()
            try await Task.sleep(for: .milliseconds(150))
        }
        #expect(canvas.drawn <= before + 1, "at most once for the clock")
        before = canvas.drawn
        model.usageUnreadable.toggle()
        model.showOffice()
        try await Task.sleep(for: .milliseconds(500))
        #expect(canvas.drawn > before)
        let far = try await holdW(hall, window, seconds: 1)
        #expect(far > (view == .walk ? 1.5 : 3), "\(far) m")
    }

    enum Panel: String, CaseIterable {
        case employeeCard, goTo, goToWithEsc, controls, controlsWithEsc, map, state, saveView, newGoal, readiness
        case settings, popover, movePicker
    }

    private func pause(_ seconds: Double = 0.7) async throws { try await Task.sleep(for: .seconds(seconds)) }

    private func openAndClose(_ panel: Panel, _ model: AppModel, _ window: NSWindow) async throws {
        let hall = model.hall
        switch panel {
        case .employeeCard:
            hall.choose("ceo")
            try await pause()
            hall.closeCard()
        case .goTo, .goToWithEsc:
            hall.showsGoTo = true
            try await pause()
            #expect(!(window.firstResponder is HallCanvas), "its search field has the keys")
            if panel == .goTo { hall.showsGoTo = false } else { try Self.send(window, .keyDown, "\u{1B}", 53) }
        case .controls, .controlsWithEsc:
            hall.showsHelp = true
            try await pause()
            if panel == .controls { hall.goBack() } else { try Self.send(window, .keyDown, "\u{1B}", 53) }
            try await pause(0.2)
            #expect(!hall.showsHelp)
        case .map:
            hall.showsMap = true
            try await pause()
            hall.showsMap = false
        case .state:
            hall.showsState = true
            try await pause()
            #expect(hall.report.contains { $0 == ("Office has the keys", "yes") })
            #expect(hall.report.contains { $0 == ("Last key", "w (13)") })
            hall.showsState = false
        case .saveView, .newGoal, .readiness: try await openAndCloseSheet(panel, model, window)
        case .settings, .popover:
            // Either takes the keys to a window of its own; the hall's lets go of them meanwhile.
            let other = Self.window(OfficeSettings(model: model), CGSize(width: 480, height: 500))
            try await pause()
            window.makeFirstResponder(nil)
            other.close()
        case .movePicker:
            window.makeFirstResponder(nil)
            hall.show(.overview)
            try await pause(1.2)
            hall.show(.fly)
            hall.takeKeys()
            try await pause(1.2)
        }
    }

    private func openAndCloseSheet(_ panel: Panel, _ model: AppModel, _ window: NSWindow) async throws {
        func show(_ isShown: Bool) {
            switch panel {
            case .saveView: model.namesView = isShown
            case .newGoal: model.showNewGoal = isShown
            default: model.showReadiness = isShown
            }
        }
        show(true)
        try await pause(1)
        #expect(!window.sheets.isEmpty)
        show(false)
        try await pause(1)
        #expect(window.sheets.isEmpty)
    }

    /// In two halves, so that they can run beside each other.
    @Test("after a panel closes, W moves the camera", arguments: Panel.allCases.prefix(6))
    func keysComeBack(panel: Panel) async throws { try await closeThenMove(panel) }

    @Test("after another panel closes, W moves the camera", arguments: Panel.allCases.dropFirst(6))
    func keysComeBackToo(panel: Panel) async throws { try await closeThenMove(panel) }

    private func closeThenMove(_ panel: Panel) async throws {
        let model = quietModel(), hall = model.hall
        let (window, _) = try await open(model, MainWindow(model: model))
        defer { window.close() }
        // Sheets are windows of their own; they stay as good as invisible too.
        let watcher = NotificationCenter.default.addObserver(
            forName: NSWindow.willBeginSheetNotification, object: window, queue: nil
        ) { _ in
            Task { @MainActor in window.sheets.forEach { $0.alphaValue = 0.02 } }
        }
        defer { NotificationCenter.default.removeObserver(watcher) }
        hall.show(.walk)
        hall.showsHelp = false
        try await pause(1.3)
        #expect(try await holdW(hall, window) > 0.4, "before it")
        try await openAndClose(panel, model, window)
        try await pause()
        let far = try await holdW(hall, window)
        #expect(far > 0.4, "after \(panel.rawValue): \(far) m, keys at \(String(describing: window.firstResponder))")
    }

    @Test("W A S D in the overview say how to get into the hall")
    func theHint() async throws {
        let model = quietModel(), hall = model.hall
        let (window, _) = try await open(model)
        defer { window.close() }
        for (key, code) in [("w", UInt16(13)), ("a", 0), ("s", 1), ("d", 2)] {
            hall.show(.overview)
            try Self.send(window, .keyDown, key, code)
            #expect(hall.hint == "Press V to walk or F to fly" && hall.view == .overview)
        }
        try Self.send(window, .keyDown, "v", 9)
        #expect(hall.hint == nil && hall.view == .walk)
    }

    @Test("a click captures the pointer, moving it looks round, and Esc lets go")
    func mouseLook() async throws {
        let model = quietModel(), hall = model.hall
        let (window, canvas) = try await open(model)
        defer { window.close() }
        var held = 0
        canvas.pointer = Pointer(hold: { held += 1 }, release: { held -= 1 })
        func click(_ point: CGPoint) throws {
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(
                    NSEvent.mouseEvent(
                        with: kind, location: canvas.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                if kind == .leftMouseDown { canvas.mouseDown(with: event) } else { canvas.mouseUp(with: event) }
            }
        }
        func move(_ right: Int64, _ down: Int64) throws {
            let made = try #require(
                CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left))
            made.setIntegerValueField(.mouseEventDeltaX, value: right)
            made.setIntegerValueField(.mouseEventDeltaY, value: down)
            canvas.mouseMoved(with: try #require(NSEvent(cgEvent: made)))
        }
        // Somewhere with nobody and nothing to open.
        func empty() throws -> CGPoint {
            let all = stride(from: 40.0, to: 960, by: 40).map { CGPoint(x: $0, y: 12) }
            return try #require(all.first { hall.stage?.hit($0, canvas.bounds.size) == nil })
        }
        try click(empty())
        #expect(held == 0, "not in the overview")
        hall.show(.walk)
        try await Task.sleep(for: .seconds(1.3))
        let stage = try #require(hall.stage), before = stage.camera.position.facing
        try move(80, 0)
        try click(empty())
        #expect(held == 1 && hall.capturesPointer)
        try move(80, 0)
        try await Task.sleep(for: .milliseconds(200))
        let turned = remainder(stage.camera.position.facing - before, 360)
        #expect(turned < -5, "to the right: \(turned)")
        try press("\u{1B}", code: 53, in: canvas)
        #expect(held == 0 && !hall.capturesPointer && hall.view == .walk, "Esc only lets go")
        try click(empty())
        #expect(held == 1)
        hall.showsGoTo = true
        try await Task.sleep(for: .milliseconds(400))
        #expect(held == 0, "Go to needs the pointer")
        try click(empty())
        #expect(held == 0)
        model.preferences.looksByMouse = false
        try click(empty())
        #expect(held == 0)
    }
}
