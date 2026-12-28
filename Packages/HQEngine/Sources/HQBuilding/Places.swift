import Foundation

/// Where people and robots sit, dock, wait and rest.
extension FloorPlan {
    /// A pod of four: two desks that meet at an angle, two places at each. Every floor has two pods, side by side.
    struct Pod: Sendable {
        let middle: Point
        let ways: [Double]
    }
    static let pods = [
        Pod(middle: Point(-1.75, 0), ways: [120, 240]), Pod(middle: Point(1.75, 0), ways: [60, 300]),
    ]
    public static let seatsPerZone = 8, seatsPerPod = 4
    /// Half a desk, how far out from its pod's middle it stands, and how much higher a standing desk is.
    static let halfDesk = (long: 0.875, deep: 0.725), reach = 1.42
    public static let raise = 0.34
    /// Which desk of a zone is a standing desk.
    static let standing = ["build": 3, "product": 0, "design": 0, "marketing": 2]
    public static func isStanding(_ zone: String, seat: Int) -> Bool { standing[zone] == seat / 2 }

    /// Who sits where when the office opens; nil is a free desk, with neither chair nor dock.
    public static let seats: [String: [String?]] = [
        "people": ["legal_assistant", nil, nil, "hr_recruiter", "executive_assistant", nil, nil, "intern"],
        "product": ["product_manager", nil, nil, nil, nil, "ux_researcher", "business_analyst", nil],
        "build": [
            "mobile_developer", nil, "devops_engineer", nil, nil, "tech_lead", "frontend_developer",
            "backend_developer",
        ],
        "quality": [nil, "technical_writer", nil, nil, nil, "qa_engineer", "security_engineer", nil],
        "design": ["brand_designer", nil, nil, nil, nil, "ui_ux_designer", nil, nil],
        "data": [nil, "data_engineer", nil, nil, nil, "ml_engineer", nil, "data_analyst"],
        "business": ["market_researcher", nil, "strategy", nil, nil, "financial_analyst", nil, "operations_manager"],
        "marketing": [
            "customer_support", nil, "content_writer", "marketing_manager", "seo_specialist", nil,
            "sales_representative", "social_media_manager",
        ],
        "hub": ["chief_of_staff", "ceo"],
    ]

    /// The middle of a desk's edge, facing the desk: the monitor is ahead, the chair or dock behind.
    public static func desk(_ seat: Int, in cell: Cell, hub: Bool = false) -> Spot {
        if hub { return Spot(cell.center + Point(seat == 0 ? -0.95 : 0.95, 0.66), facing: 180, deck: cell.deck) }
        let pod = pods[seat / seatsPerPod], way = pod.ways[seat % seatsPerPod / 2]
        return Spot(cell.center + pod.middle, facing: way, deck: cell.deck)
            .offset(reach + 0.1, 0, turn: Double(seat % 2) * 180).offset(0, -0.7)
    }
    /// Where the one who works there sits or docks.
    public static func work(at desk: Spot, _ look: Look) -> Spot { desk.offset(0, look == .human ? -0.36 : -0.4) }
    /// Where a visitor stands: beside the chair, looking at the same screen.
    public static func beside(_ desk: Spot) -> Spot { desk.offset(-0.78, -0.75, turn: -35) }

    // MARK: Rooms

    /// Seats in the meeting room: people on one side of the table, robots docked on the other.
    public static func meetingSeats(_ look: Look) -> [Spot] {
        (0..<5).map { index in
            let x = (Double(index) - 2) * 1.3
            return look == .human
                ? Spot(Place.meeting.center + Point(x, -0.95), facing: 0, deck: .gallery)
                : Spot(Place.meeting.center + Point(-x, 1.0), facing: 180, deck: .gallery)
        }
    }
    public static func trainingSeat(_ look: Look, _ row: Int = 0) -> Spot {
        let y = row % 2 == 0 ? -1.6 : 0.4
        return Spot(
            Place.training.center + (look == .human ? Point(-0.7, y - 0.62) : Point(0.7, y - 0.72)), deck: .gallery)
    }

    public struct Rest: Hashable, Sendable {
        public let spot: Spot
        public let place: String
        public let sits: Bool
        /// Sitting back, moving, or lying down.
        public enum Kind: String, Hashable, Sendable { case quiet, active, nap }
        public let kind: Kind
        /// What the body does there; nil is the look's own way to rest.
        public let pose: String?
        /// How high the feet are over the floor: on a treadmill, or up the climbing wall.
        public let height: Double
        /// The item that brings it; nil is always there.
        public let perk: Perk?

        init(
            spot: Spot, place: String, sits: Bool, pose: String? = nil, height: Double = 0, kind: Kind = .quiet,
            perk: Perk? = nil
        ) {
            (self.spot, self.place, self.sits, self.kind) = (spot, place, sits, kind)
            (self.pose, self.height, self.perk) = (pose, height, perk)
        }
    }

    /// Where people go when they have no task: the lounge, a coffee corner on each side, the Library, then the gallery's
    /// armchairs.
    static let sofas: [(turn: Double, seats: Double)] = [(90, 3), (-30, 3), (210, 3)], sofaOut = 2.5, armchairOut = 2.7
    static let nooks = [Point(-17, 38.0), Point(-17, 47.2), Point(25.2, 58.4)]
    public static let breaks: [Rest] = {
        let lounge = Cell(1, 2).center
        func sofa(_ turn: Double, _ x: Double) -> Rest {
            let middle = Spot(lounge, facing: turn - 90).offset(0, sofaOut, turn: 180)
            return Rest(spot: middle.offset(x, 0.04), place: "lounge", sits: true)
        }
        func easy(_ turn: Double) -> Rest {
            let spot = Spot(lounge, facing: turn - 90).offset(0, armchairOut, turn: 180)
            return Rest(spot: spot, place: "lounge", sits: true)
        }
        func chair(_ x: Double, _ y: Double, _ turn: Double, _ place: String, _ deck: Deck = .hall) -> Rest {
            Rest(spot: Spot(Point(x, y), facing: turn, deck: deck), place: place, sits: true)
        }
        func stand(_ x: Double, _ y: Double, _ turn: Double, _ place: String) -> Rest {
            Rest(spot: Spot(Point(x, y), facing: turn), place: place, sits: false)
        }
        return [
            sofa(90, 0), stand(14.7, 54.85, 200, "coffee"), stand(-8.9, 56.95, 20, "library"), sofa(-30, -0.45),
            stand(-15.65, 17.8, 190, "kitchen"), chair(-6.4, 56.5, 150, "library"), easy(150),
            stand(15.9, 54.7, 100, "coffee"), stand(-15.6, 19.0, 60, "kitchen"), sofa(210, 0.45),
            chair(-9.6, 56.5, -150, "library"), sofa(90, 0.9), stand(17.4, 54.75, 230, "coffee"), easy(30),
            stand(-15.7, 20.6, 130, "kitchen"), sofa(-30, 0.45), stand(18.5, 54.7, 120, "coffee"), sofa(210, -0.45),
            sofa(90, -0.9), stand(-7.3, 56.95, -10, "library"),
        ]
            + nooks.flatMap { nook in
                [
                    chair(nook.x - 0.75, nook.y + 0.2, -60, "gallery", .gallery),
                    chair(nook.x + 0.75, nook.y + 0.2, 60, "gallery", .gallery),
                ]
            }
    }()

    /// The charging dock's places, the near side first so that the overview sees the faces. A longer hall gets a second rail.
    public static func chargers(rows: Int) -> [Spot] {
        charging(rows: rows).flatMap { middle in
            [180.0, 0.0].flatMap { side in
                (0..<10).map { index in
                    Spot(middle + Point((Double(index) - 4.5) * 0.9, 0), facing: side).offset(0, 0.62)
                }
            }
        }
    }
    public static func charging(rows: Int) -> [Point] {
        [Place.charging.center] + (rows > 0 ? [Place.charging.center + Point(0, -3.25)] : [])
    }

    /// Large plants and long benches on the ground, few of each, beside the ways and at the walls (owner change 22).
    public static let plants = [
        (-18.5, 23.2), (-18.5, 29.0), (-18.5, 40.6), (27.6, 20.4), (27.6, 41.6), (27.6, 52.4), (-7.0, 4.3), (-1.8, 4.3),
        (27.6, 7.4), (29.4, 22.7), (29.5, 30.9), (41.8, 25.0), (41.9, 42.2),
    ].map { Point($0.0, $0.1) }
    public static let benches = [
        Spot(Point(-18.7, 43.6), facing: 90), Spot(Point(27.7, 17.0), facing: -90),
        Spot(Point(27.7, 44.6), facing: -90), Spot(Point(-6.0, 1.2), facing: 180),
        Spot(Point(34.0, 25.3), facing: 0), Spot(Point(34.0, 29.3), facing: 180),
    ]

    /// The outbox shelf stands along the wall beside the door; whoever waits looks at it, in rows of six.
    public static func waiting(_ number: Int) -> Spot {
        Spot(Point(-17.85 + 0.85 * Double(number / 6), 5.25 + 0.65 * Double(number % 6)), facing: 90)
    }
    /// The owner's own figure: beside the outbox, or at their balcony's rail.
    public static let ownerAtOutbox = Spot(Point(-16.1, 5.6), facing: 70)
    public static let ownerOnBalcony = Spot(Place.balcony.center + Point(1.9, 0.6), facing: -100, deck: .gallery)
    /// Where a walk begins: a few steps in from the door, past the welcome rug, with the whole office ahead (owner change 22).
    public static let welcome = Spot(Point(-13.2, 6.4), facing: -58)
    public static let outside = Spot(Point(west - 0.7, 2.8), facing: -90)
    public static let inside = Spot(Point(west + 0.9, 2.8), facing: -90)
    /// The crate: a new robot rolls out of it.
    public static let crate = Spot(Place.unpacking.center + Point(-0.55, 0.55), facing: 218)
    public static let greeter = Spot(Point(-16.1, 11.5), facing: 80)
    /// Where HR says hello to someone at the door: before the reception desk (owner change 22).
    public static let doorGreeter = Spot(Point(-8.4, 3.4), facing: 90)
}
