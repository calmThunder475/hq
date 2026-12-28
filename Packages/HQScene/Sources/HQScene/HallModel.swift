import AppKit
import Foundation
import HQBuilding
import Observation

/// What the app holds on to: the stage once its models are loaded, and what the overlay needs from it. The app calls
/// `show` whenever it has news; the picture is only drawn while something in it changes.
@MainActor @Observable public final class HallModel {
    public enum State: Equatable, Sendable {
        case loading, ready
        /// 3D can't start on this Mac: the app shows its plain list.
        case failed(String)
    }

    public struct News: Equatable, Sendable {
        public var scene: OfficeScene
        public var building: Building
        public var settings: Stage.Settings
        public var boards: [Board]
        /// Where the owner's figure stands, if it is on.
        public var owner: Spot?
        public init(
            scene: OfficeScene, building: Building, settings: Stage.Settings, boards: [Board], owner: Spot? = nil
        ) {
            (self.scene, self.building, self.settings, self.boards) = (scene, building, settings, boards)
            self.owner = owner
        }
    }

    public private(set) var state = State.loading
    /// Models that couldn't be read; a grey block stands in for each.
    public private(set) var missing: [String] = []
    /// Goes up with every picture, so that badges and marks stay on their places.
    public private(set) var picture = 0
    /// Who is chosen: their card is open.
    public var selected: String?
    public var showsBadges = true { didSet { if showsBadges != oldValue { onBadges(showsBadges) } } }
    /// The small names of places, all of them (View, Show place names).
    public var showsPlaces = false
    /// What the pointer is over; its name shows.
    public internal(set) var hovered: Stage.Hover?
    /// The app remembers whether the badges are on.
    @ObservationIgnored public var onBadges: (Bool) -> Void = { _ in }
    /// The mini-map, the "Go to" list and the card with the controls.
    public var showsMap = false
    public var showsGoTo = false
    public var showsHelp = false
    /// The panel with what the keys and the camera are doing (⌥⌘M).
    public var showsState = false
    /// A click in Walk or Fly captures the pointer to look round.
    @ObservationIgnored public var looksByMouse = true
    public internal(set) var capturesPointer = false
    /// One line that goes away by itself.
    public internal(set) var hint: String?
    @ObservationIgnored var hintEnds: Task<Void, Never>?
    /// The place Tab has stopped at; Return goes there.
    public internal(set) var aimed: Destination?
    /// Everyone's names, for the list of places.
    public var names: [String: String] = [:]
    /// Where the owner is, in words, while they fly or walk.
    public internal(set) var whereabouts = ""
    /// The controls are shown once, the first time the owner flies or walks.
    @ObservationIgnored public var onMove: (Camera.View) -> Void = { _ in }
    @ObservationIgnored public var onArrive: (String) -> Void = { _ in }
    @ObservationIgnored public var onAim: (Destination) -> Void = { _ in }
    /// What the owner clicked, for the app to open.
    @ObservationIgnored public var onHit: (Stage.Hit) -> Void = { _ in }
    /// Someone was double-clicked: the app shows their work.
    @ObservationIgnored public var onWatch: (String) -> Void = { _ in }
    /// Space in the overview: the app pauses the chosen one, or lets them go on.
    @ObservationIgnored public var onPause: (String) -> Void = { _ in }
    /// Something that just happened; the app plays the chime for a shipped goal.
    @ObservationIgnored public var onMoment: (Moment) -> Void = { _ in }
    @ObservationIgnored public private(set) var painter: Painter?
    /// Everyone's face, by role and look, as they are asked for.
    var portraits: [String: CGImage] = [:]
    @ObservationIgnored var portraitist: Portraits?
    @ObservationIgnored var drawing: Set<String> = []
    @ObservationIgnored var lastPortrait: Task<Void, Never>?
    @ObservationIgnored private var news: News?
    @ObservationIgnored private var shown = Date.distantPast
    @ObservationIgnored private var boards: [Board] = []
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored weak var canvas: HallCanvas?

    public init() {}

    public var stage: Stage? { painter?.stage }

    /// Loads the models once. It needs the first news, because the hall is built from it.
    public func load(from folder: URL, opensOnBalcony: Bool) async {
        guard painter == nil, !isLoading, let first = news else { return }
        isLoading = true
        defer { isLoading = false }
        let pieces = await Pieces(folder: folder)
        let stage = await Stage(first.building, pieces, opensOnBalcony: opensOnBalcony)
        do {
            let painter = try Painter(stage)
            apply(news ?? first, to: stage)
            // The first picture compiles the shaders; it is drawn out of sight.
            if let texture = painter.texture(64, 46) { try await painter.frame(texture) }
            self.painter = painter
            stage.onNews = { [weak self] in
                self?.canvas?.wake()
                self?.redraw()
            }
            missing = pieces.missing
            state = .ready
            apply(news ?? first, to: stage)
            canvas?.wake()
            await stage.readAir()
            canvas?.wake()
        } catch {
            state = .failed("\(error.localizedDescription)")
        }
    }

    /// The same news again draws nothing: a quiet office rests, and only every 30 seconds the clock gets its turn (the
    /// daylight, the breaks).
    public func show(_ next: News, now: Date = Date()) {
        let isSame = next == news && abs(now.timeIntervalSince(shown)) < 30
        news = next
        guard let stage, !isSame else { return }
        shown = now
        apply(next, to: stage)
        canvas?.wake()
    }

    private func apply(_ next: News, to stage: Stage) {
        let moments = stage.show(next.scene, building: next.building, settings: next.settings, now: Date())
        stage.showOwner(at: next.owner)
        if next.boards != boards {
            boards = next.boards
            stage.showBoards(next.boards)
        }
        if state == .ready { moments.forEach(onMoment) }
        if let selected, next.building.workers[selected] == nil { self.selected = nil }
    }

    public var labels: Stage.Labels {
        Stage.Labels(
            showsBadges: showsBadges, showsPlaces: showsPlaces, hovered: hovered, chosen: selected, names: names)
    }

    /// The pointer moved, or left. No new picture for it, only the labels.
    func point(at place: CGPoint?, _ size: CGSize) {
        let next = place.flatMap { stage?.hover($0, size) }
        if next != hovered { hovered = next }
    }

    func redraw() { picture &+= 1 }

    func drew() {
        picture &+= 1
        guard let stage, stage.camera.view != .overview, stage.camera.journey == nil else { return }
        let now = stage.whereabouts
        guard now != whereabouts else { return }
        whereabouts = now
        onArrive(now)
    }
}
