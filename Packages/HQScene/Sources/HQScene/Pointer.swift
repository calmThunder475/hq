import AppKit

/// The Mac's pointer: held in its place and hidden while it looks round, and given back afterwards.
@MainActor public struct Pointer {
    let hold: () -> Void
    let release: () -> Void

    public init(hold: @escaping () -> Void, release: @escaping () -> Void) {
        (self.hold, self.release) = (hold, release)
    }

    static let system = Pointer {
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
    } release: {
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
    }
}

/// Mouse-look (owner change 16): a click on nothing in particular, in Walk or Fly, captures the pointer; then moving the
/// mouse looks round without a button. Esc lets go, and so does anything that opens over the office.
extension HallCanvas {
    public var isCaptured: Bool { capturedAt != nil }

    func capture(_ now: TimeInterval) {
        // A panel over the hall needs the pointer for its buttons.
        guard !isCaptured, !model.showsHelp, !model.showsGoTo else { return }
        capturedAt = now
        pointer.hold()
        model.point(at: nil, bounds.size)
        model.capturesPointer = true
    }

    public func letGoOfPointer() {
        guard isCaptured else { return }
        capturedAt = nil
        pointer.release()
        model.capturesPointer = false
    }

    /// The pointer looks round while it is captured, and otherwise names what it is over.
    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self))
    }

    public override func mouseMoved(with event: NSEvent) {
        if isCaptured { lookRound(event) } else { model.point(at: place(event), bounds.size) }
    }

    public override func mouseExited(with event: NSEvent) { model.point(at: nil, bounds.size) }

    func lookRound(_ event: NSEvent) { model.handle(.drag(event.deltaX, event.deltaY)) }

    /// The pointer is out of sight, so a click means the middle of the picture. The second half of the double-click
    /// that captured it still means the place where it was.
    func clickCaptured(_ event: NSEvent) {
        let isSameClick = event.clickCount == 2 && event.timestamp - (capturedAt ?? 0) < NSEvent.doubleClickInterval
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let isOnSomething = model.click(
            isSameClick ? place(event) : middle, bounds.size, twice: event.clickCount == 2)
        if isOnSomething { letGoOfPointer() }
    }

    // MARK: For the ⌥⌘M panel

    func note(_ event: NSEvent) {
        let name = event.charactersIgnoringModifiers.map { $0 == "\u{1B}" ? "esc" : $0 } ?? ""
        lastKey = "\(name) (\(event.keyCode))"
        if model.showsState { model.redraw() }
    }

    var keysHeld: String {
        let names: [UInt16: String] = [
            13: "W", 0: "A", 1: "S", 2: "D", 12: "Q", 14: "E", 123: "left", 124: "right", 125: "down", 126: "up",
        ]
        return down.compactMap { names[$0] }.sorted().joined(separator: " ")
    }
}
