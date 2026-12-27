import AppKit

extension HallCanvas {
    // MARK: The mouse and the trackpad

    func place(_ event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    public override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !isCaptured else { return clickCaptured(event) }
        pressed = place(event)
        isDragging = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard !isCaptured else { return lookRound(event) }
        guard let pressed else { return }
        let now = place(event)
        if !isDragging, hypot(now.x - pressed.x, now.y - pressed.y) < 4 { return }
        isDragging = true
        model.handle(.drag(event.deltaX, event.deltaY))
    }

    public override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard pressed != nil, !isDragging else { return }
        let isTwice = event.clickCount == 2, isOnSomething = model.click(place(event), bounds.size, twice: isTwice)
        if !isOnSomething, !isTwice, model.looksByMouse, model.view != .overview { capture(event.timestamp) }
    }

    /// The right button moves sideways and up.
    public override func rightMouseDragged(with event: NSEvent) { model.handle(.pan(event.deltaX, event.deltaY)) }

    /// Two fingers pan; a mouse wheel zooms.
    public override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas {
            model.handle(.pan(event.scrollingDeltaX, event.scrollingDeltaY))
        } else {
            model.handle(.zoom(1 + max(-0.5, min(0.5, event.scrollingDeltaY * 0.06))))
        }
    }

    public override func magnify(with event: NSEvent) { model.handle(.zoom(1 + event.magnification)) }

    public override func rotate(with event: NSEvent) {
        model.handle(.rotate(Double(event.rotation) * .pi / 180))
    }

    // MARK: Keys. They only come here while no text field has them.

    /// Moving keys work while they are down, by their place on the keyboard: W A S D is the same corner on every layout.
    private static let moving: [UInt16: WritableKeyPath<Camera.Drive, Double>] = [
        13: \.forward, 1: \.forward, 0: \.side, 2: \.side, 12: \.rise, 14: \.rise,
        126: \.forward, 125: \.forward, 123: \.side, 124: \.side,
    ]
    /// W A S D. In the overview they say how to get into the hall.
    private static let letters: Set<UInt16> = [13, 0, 1, 2]
    private static let backward: Set<UInt16> = [1, 0, 12, 125, 123]

    public override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .control, .option])
        note(event)
        guard mods.isEmpty || mods == .option, press(event, looks: mods == .option) else {
            return super.keyDown(with: event)
        }
    }

    public override func keyUp(with event: NSEvent) {
        defer { if model.showsState { model.redraw() } }
        guard down.remove(event.keyCode) != nil else { return super.keyUp(with: event) }
        drive(event.modifierFlags)
    }

    public override func flagsChanged(with event: NSEvent) {
        super.flagsChanged(with: event)
        // With ⌘ down no key-up comes: the owner would walk on by themselves.
        if event.modifierFlags.contains(.command) { down = [] }
        drive(event.modifierFlags)
    }

    public override func resignFirstResponder() -> Bool {
        letGoOfKeys()
        return super.resignFirstResponder()
    }

    func letGoOfKeys() {
        down = []
        drive([])
    }

    private func drive(_ mods: NSEvent.ModifierFlags) {
        var drive = Camera.Drive(isFast: mods.contains(.shift))
        for key in down {
            guard let part = Self.moving[key] else { continue }
            drive[keyPath: part] = max(-1, min(1, drive[keyPath: part] + (Self.backward.contains(key) ? -1 : 1)))
        }
        model.drive(drive)
    }

    private func press(_ event: NSEvent, looks: Bool) -> Bool {
        if model.view != .overview, !looks, Self.moving[event.keyCode] != nil {
            down.insert(event.keyCode)
            drive(event.modifierFlags)
            return true
        }
        if model.view == .overview, !looks, Self.letters.contains(event.keyCode) {
            model.hintToMove()
            return true
        }
        switch event.specialKey {
        case .leftArrow: arrow(-1, 0, looks)
        case .rightArrow: arrow(1, 0, looks)
        case .upArrow: arrow(0, 1, looks)
        case .downArrow: arrow(0, -1, looks)
        case .home: model.goHome()
        case .tab, .backTab: return tab(event.modifierFlags.contains(.shift) ? -1 : 1)
        case .carriageReturn, .enter: return model.goToAimed()
        default: return !looks && letter(event.charactersIgnoringModifiers?.lowercased())
        }
        return true
    }

    private func letter(_ key: String?) -> Bool {
        switch key {
        case "v": model.toggleView()
        case "f": model.show(.fly)
        case "b": model.toggleBadges()
        case "m": model.showsMap.toggle()
        case "?": model.showsHelp.toggle()
        case " ":
            guard model.view == .overview, let chosen = model.selected else { return false }
            model.onPause(chosen)
        case "\u{1B}": if isCaptured { letGoOfPointer() } else { model.goBack() }
        default: return false
        }
        return true
    }

    private func tab(_ step: Int) -> Bool {
        if model.aimNext(step) { return true }
        if step > 0 { window?.selectNextKeyView(self) } else { window?.selectPreviousKeyView(self) }
        return true
    }

    /// Round the hall in the overview, or along it with ⌥; inside, ⌥ looks round.
    private func arrow(_ across: Double, _ along: Double, _ option: Bool) {
        guard model.view == .overview else { return model.handle(.look(across * 40, along * 25)) }
        model.handle(option ? .pan(-across * 40, along * 40) : .drag(across * 20, along * 20))
    }

    public override var focusRingMaskBounds: NSRect { bounds }
    public override func drawFocusRingMask() { bounds.fill() }
}
