import CoreGraphics
import Foundation
import HQBuilding
import simd

/// The owner's camera: the overview, flying and walking (owner change 14), the balcony it opens on, and an employee it
/// follows. Inside the building every move is checked against what is there.
public struct Camera: Equatable, Sendable {
    public enum View: String, Codable, Sendable, CaseIterable { case overview, fly, walk }

    /// What the camera has to know about the office to move in it.
    struct World {
        var building: Building
        var ways: Ways
        var airs: Airs?
        var doors: [Door] = []
        /// Everyone's feet.
        var others: [Vec] = []
        var lift = 0.0
        var isStill = false
        var isGentle = false
        /// The owner's speed: 1 is the normal one.
        var pace = 1.0
        /// Dragging right looks left, and down looks up.
        var isInverted = false
    }

    /// What the owner's keys ask for: -1 to 1 each.
    public struct Drive: Equatable, Sendable {
        public var forward = 0.0, side = 0.0, rise = 0.0, isFast = false
        public init(forward: Double = 0, side: Double = 0, rise: Double = 0, isFast: Bool = false) {
            (self.forward, self.side, self.rise, self.isFast) = (forward, side, rise, isFast)
        }
        var isIdle: Bool { forward == 0 && side == 0 && rise == 0 }
        /// The same keys, whether or not Shift is down.
        func isLike(_ other: Drive) -> Bool { forward == other.forward && side == other.side && rise == other.rise }
    }

    /// On the way from one picture to the next.
    enum Journey: Equatable, Sendable {
        case ease(from: Lens, length: Double, wait: Double)
        /// Along open space, round everything.
        case glide(points: [Vec], from: Lens, length: Double)
        /// In the lift, from this height of the eyes.
        case ride(from: Double, length: Double)
        /// Down the slide, looking ahead.
        case slide(points: [Vec], length: Double)
        /// The way is still being looked for; after a moment the picture fades instead.
        case seek(from: Lens)
        /// With Reduce Motion, or where there is no way: the picture fades out here and in there.
        case fade(from: Lens)
    }

    public internal(set) var view = View.overview
    /// The employee it stays with, and whether it goes on when the work changes hands.
    public internal(set) var watching: String?
    public internal(set) var lens: Lens
    /// The approved overview, untouched. Only from there does the camera move by itself when the hall grows.
    public internal(set) var isHome = true
    /// The floor the overview looks at.
    public internal(set) var level = Deck.hall
    /// How much of the picture is covered, while it fades.
    public internal(set) var veil = 0.0
    public var drive = Drive()
    /// Metres the hall has grown at the entrance.
    public internal(set) var front = 0.0
    /// The items that change where there is floor.
    var perks: Set<Perk> = []

    /// A way the camera wants, for whoever looks for it.
    struct Quest: Equatable, Sendable { var number = 0, from = Vec(0, 0, 0), goal = Vec(0, 0, 0) }
    var quest = Quest()
    /// The stair, while the owner goes over it, and the keys it began with.
    var climb: Climb?
    var climbKeys = Drive()
    /// Seconds since the owner last looked round by themselves.
    var looked = 10.0
    /// Why the last step wasn't taken; nil when it was.
    var refusal: Walker.Refusal?
    var journey: Journey?
    var passed = 0.0
    var held = 0.0
    // The overview turns round a point on the floor.
    var target = Vec(0, 0, 0)
    var turn = 0.0
    var tilt = 0.0
    var distance = 0.0
    // Inside, it is somewhere and looks round.
    var eye = Vec(-2.4, 1.65, -0.9)
    var heading = 0.0
    var nod = 0.0
    var walker = Walker(Spot(Point(-2.4, 0.9)))
    var speed = Vec(0, 0, 0)
    /// Where they step aside to, for someone who has to pass.
    var aside: Point?

    static let eyes: Float = 1.65
    /// How far the camera keeps from the middle of anyone.
    static let apart = Float(Walker.apart)
    static let away = Lens(eye: Vec(24, 84, 54), target: Vec(9.6, 0, -30), angle: 46)
    static let balcony = Lens(eye: Vec(-16.0, 6.65, -15.4), target: Vec(6.5, 1.4, -31), angle: 74)

    /// Opens on the balcony's view, then eases once to the overview; with Reduce Motion on the overview (R5).
    public init(opensOnBalcony: Bool = false) {
        lens = Self.away
        home()
        lens = goal
        guard opensOnBalcony else { return }
        lens = Self.balcony
        journey = .ease(from: Self.balcony, length: 2.6, wait: 1.4)
    }

    mutating func home() {
        let away = Self.overview(front: front), way = away.eye - away.target
        isHome = true
        target = away.target + Vec(0, Float(level.height), 0)
        distance = Double(simd_length(way))
        tilt = asin(Double(way.y) / distance)
        turn = atan2(Double(way.x), Double(way.z))
    }

    /// The approved picture; for a longer hall from further back, until as much of it is in the frame as before.
    static func overview(front: Double) -> Lens {
        guard front < 0 else { return away }
        let size = CGSize(width: 100, height: 72), way = away.eye - away.target
        func edges(_ lens: Lens, _ front: Double) -> (low: Double, high: Double) {
            let corners = [Point(FloorPlan.west, front), Point(FloorPlan.east, front), Point(Wing.east, 0)]
            let near = corners.compactMap { lens.project(Vec($0, 0), size)?.point.y }
            let far = lens.project(Vec(Point(0, FloorPlan.long), FloorPlan.top), size)?.point.y ?? 0
            return (near.max() ?? .infinity, far)
        }
        let wanted = edges(away, 0)
        var lens = away
        for step in 1...200 {
            // Further back by a hundredth at a time, with the far wall kept at the top.
            lens.target.z = away.target.z + Float(-front) * 0.5
            lens.eye = lens.target + way * (1 + Float(step) * 0.01)
            for _ in 0..<40 where edges(lens, front).high > wanted.high {
                lens.target.z += 0.4
                lens.eye.z += 0.4
            }
            if edges(lens, front).low <= wanted.low { break }
        }
        return lens
    }

    /// Where the camera wants to be.
    var goal: Lens {
        guard view == .overview else {
            return Lens(eye: eye, target: eye + ahead, angle: view == .walk ? 88 : 74)
        }
        let flat = cos(tilt) * distance
        let way = Vec(Float(sin(turn) * flat), Float(sin(tilt) * distance), Float(cos(turn) * flat))
        return Lens(eye: target + way, target: target, angle: Self.away.angle)
    }

    /// The way it looks, one metre long.
    var ahead: Vec {
        Vec(Float(-sin(heading) * cos(nod)), Float(sin(nod)), Float(-cos(heading) * cos(nod)))
    }

    public var isMoving: Bool {
        journey != nil || veil > 0 || lens != goal || !(drive.isIdle && speed == .zero) || aside != nil
    }
    /// From outside through the roof that isn't drawn.
    var isComingIn: Bool {
        if case .ease = journey { true } else { false }
    }
    /// Above the floor of whoever stands there: the plan's point, and which way it looks in the plan's degrees.
    public var position: Spot {
        let point = lens.eye.ground, way = lens.target - lens.eye
        return Spot(point, facing: atan2(Double(-way.x), Double(-way.z)) * 180 / .pi, deck: deck)
    }
    /// The floor the camera is on.
    public var deck: Deck {
        switch view {
        case .overview: level
        case .walk: walker.deck
        case .fly:
            isInLift && eye.y > Float(FloorPlan.deck) && eye.y < Float(Deck.roof.height) ? .gallery : deck(under: eye)
        }
    }

    func deck(under place: Vec) -> Deck { Self.deck(under: place, perks) }
    static func deck(under place: Vec, _ perks: Set<Perk>) -> Deck {
        let box = Wing.terrace, point = place.ground, edge = 0.6
        if perks.contains(.terrace), place.y > Float(Deck.roof.height) - 0.3, point.x > box.left - edge,
            point.x < box.right + edge, point.y > box.near - edge
        {
            return .roof
        }
        if place.y > Float(FloorPlan.storey) - 0.5 {
            return .level(1 + Int((Double(place.y) + 0.4) / FloorPlan.storey))
        }
        return place.y > Float(FloorPlan.deck) && Ways.isUpstairs(place.ground, 0, perks) ? .gallery : .hall
    }

    mutating func ease(_ seconds: Double = 0.9) {
        (journey, passed) = (.ease(from: lens, length: seconds, wait: 0), 0)
    }
}
