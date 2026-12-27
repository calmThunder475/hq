import AppKit
import HQBuilding
import HQScene
import SwiftUI
import Testing

@testable import HQ

func screenIsLocked() -> Bool {
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
}

/// The office in a real window for the tests of its keys. The window can hardly be seen and lets every click through, and
/// the keys are handed to it directly, so the Mac can be used meanwhile.
@MainActor protocol OfficeInAWindow {}

struct NeverDrawn: Error {}

extension OfficeInAWindow {
    func open(_ model: AppModel, _ view: some View) async throws -> (window: NSWindow, canvas: HallCanvas) {
        let window = Self.window(view, CGSize(width: 1000, height: 700))
        for _ in 0..<300 {
            try await Task.sleep(for: .milliseconds(100))
            if let canvas = Self.canvas(in: window.contentView), canvas.drawn > 0 {
                canvas.pointer = Pointer(hold: {}, release: {})
                return (window, canvas)
            }
        }
        window.close()
        throw NeverDrawn()
    }
    func open(_ model: AppModel) async throws -> (window: NSWindow, canvas: HallCanvas) {
        try await open(model, OfficeView(model: model))
    }

    static func window(_ view: some View, _ size: CGSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: 40, y: 40), size: size), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        (window.alphaValue, window.ignoresMouseEvents) = (0.02, true)
        // Above the others and on every Space: a covered window isn't drawn, and the Mac may be in use.
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        return window
    }

    static func canvas(in view: NSView?) -> HallCanvas? {
        guard let view else { return nil }
        return (view as? HallCanvas) ?? view.subviews.lazy.compactMap { canvas(in: $0) }.first
    }

    func press(_ key: String, code: UInt16, in canvas: HallCanvas) throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: canvas.window?.windowNumber ?? 0, context: nil, characters: key,
                charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
        canvas.keyDown(with: event)
    }

    func quietModel() -> AppModel {
        let model = AppModel()
        // Not what an earlier run left behind.
        model.preferences = OfficePreferences()
        model.preferences.knowsMoves = true
        model.preferences.opensOnBalcony = false
        // Always office hours, whenever the test runs.
        (model.preferences.morning, model.preferences.evening) = (0, 24 * 60)
        model.building = .opening()
        model.showOffice()
        return model
    }
}
