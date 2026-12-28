import AppKit
import HQBuilding
import QuartzCore
import SwiftUI

/// The office's picture. Badges and marks go on top, in SwiftUI.
public struct HallView: NSViewRepresentable {
    let model: HallModel
    public init(model: HallModel) { self.model = model }
    public func makeNSView(context: Context) -> HallCanvas { HallCanvas(model) }
    public func updateNSView(_ view: HallCanvas, context: Context) { view.report() }
    public static func dismantleNSView(_ view: HallCanvas, coordinator: ()) { view.stop() }
}

/// Draws into its own Metal layer, sixty times a second while something moves, twenty while people only type, and not at
/// all while nothing changes or nobody can see it.
public final class HallCanvas: NSView {
    let model: HallModel
    private let metal = CAMetalLayer()
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var pace = Stage.Pace.full
    private var skipped = 0
    private var underWay = 0
    /// The camera of the last picture.
    private var shownCamera: Camera?
    var pressed: NSPoint?
    var isDragging = false
    var down: Set<UInt16> = []
    /// The last key that came here, for the ⌥⌘M panel.
    var lastKey = ""
    /// Holds the pointer still and out of sight while it looks round. Tests leave the Mac's own pointer alone.
    public var pointer = Pointer.system
    var capturedAt: TimeInterval?
    private var focus: NSKeyValueObservation?
    /// Pictures drawn since launch; tests read it to see that a quiet office draws none.
    public private(set) var drawn = 0

    init(_ model: HallModel) {
        self.model = model
        super.init(frame: .zero)
        metal.pixelFormat = .bgra8Unorm_srgb
        metal.framebufferOnly = false
        metal.maximumDrawableCount = 3
        metal.isOpaque = true
        layer = metal
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    public override var acceptsFirstResponder: Bool { true }
    public override var isFlipped: Bool { true }
    public override var isOpaque: Bool { true }
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: When to draw

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = nil
        unwatch()
        guard let window else { return }
        report()
        let link = displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
        NotificationCenter.default.addObserver(
            self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification,
            object: window)
        NotificationCenter.default.addObserver(
            self, selector: #selector(windowLeft), name: NSWindow.didResignKeyNotification, object: window)
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didEndSheetNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keysAreFree), name: name, object: window)
        }
        // A panel that closes with a text field in it leaves the keys to nobody.
        focus = window.observe(\.firstResponder) { [weak self] _, _ in
            Task { @MainActor in self?.keysAreFree() }
        }
        window.makeFirstResponder(self)
        resize()
    }

    /// SwiftUI makes more than one of these for a page and shows only one. The model has to know the one in the window:
    /// with another, nothing would wake the picture once it rests, and the keys could never come back (finding 26).
    func report() { if window != nil { model.canvas = self } }

    func stop() {
        letGoOfPointer()
        if model.canvas === self { model.canvas = nil }
        link?.invalidate()
        link = nil
        unwatch()
    }

    private func unwatch() {
        focus = nil
        for name in [
            NSWindow.didChangeOcclusionStateNotification, NSWindow.didResignKeyNotification,
            NSWindow.didBecomeKeyNotification, NSWindow.didEndSheetNotification,
        ] {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
        }
    }

    @objc private func visibilityChanged() { wake() }

    private var isSeen: Bool { window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor }

    /// Something changed. Time that passed while the picture rested still counts, up to a blink.
    func wake() {
        guard isSeen else {
            link?.isPaused = true
            return refresh()
        }
        pace = .full
        link?.isPaused = false
    }

    /// Behind other windows nothing moves, but a new view gets one picture where it ends, so the window is never stale
    /// (owner change 22). News alone draws nothing.
    private func refresh() {
        guard window != nil, let painter = model.painter, painter.stage.camera != shownCamera, underWay < 2 else {
            return
        }
        for _ in 0..<60 where painter.stage.camera.isMoving { painter.stage.step(0.1) }
        draw(painter, 1.0 / 60)
    }

    public override func layout() {
        super.layout()
        resize()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        resize()
    }

    private func resize() {
        let scale = window?.backingScaleFactor ?? 2
        let size = CGSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
        guard metal.drawableSize != size || metal.contentsScale != scale else { return }
        metal.contentsScale = scale
        metal.drawableSize = size
        model.stage?.stir(for: 0.2)
        wake()
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard isSeen, let painter = model.painter else {
            link.isPaused = true
            last = nil
            return
        }
        // Two pictures at a time: a slow one never piles up others behind it.
        guard underWay < 2 else { return }
        if pace == .calm, skipped < 2 {
            skipped += 1
            return
        }
        skipped = 0
        let now = link.timestamp, passed = last.map { min(now - $0, 0.1) } ?? 1.0 / 60
        last = now
        pace = painter.stage.step(passed)
        draw(painter, passed)
        if pace == .rest {
            link.isPaused = true
            last = nil
        }
    }

    private struct Ready: @unchecked Sendable { let drawable: any CAMetalDrawable }

    private func draw(_ painter: Painter, _ passed: Double) {
        if metal.device == nil { metal.device = painter.device }
        guard bounds.width > 1, let drawable = metal.nextDrawable() else { return }
        underWay += 1
        let ready = Ready(drawable: drawable)
        do {
            try painter.draw(drawable.texture, passed) { [weak self] in
                ready.drawable.present()
                Task { @MainActor in self?.underWay -= 1 }
            }
            drawn += 1
            shownCamera = painter.stage.camera
            model.drew()
        } catch { underWay -= 1 }
    }

    // MARK: Who has the keys

    /// Nobody has them: only the window itself does.
    private var isFocusFree: Bool {
        guard let window, window.attachedSheet == nil else { return false }
        return window.firstResponder == nil || window.firstResponder === window
    }
    public var hasKeys: Bool { window?.firstResponder === self }

    @objc func keysAreFree() {
        if isFocusFree { window?.makeFirstResponder(self) }
        if model.showsState { model.redraw() }
    }

    @objc private func windowLeft() {
        letGoOfKeys()
        letGoOfPointer()
    }
}
