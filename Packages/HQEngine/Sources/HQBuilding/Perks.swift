import Foundation

/// Something in the office the owner can switch off (owner change 18). Everything is there from the start.
public enum Perk: String, Codable, CaseIterable, Sendable, Identifiable {
    case machines, boxingBag, arcadeRow, pool, foosball, pantry, phoneRow
    case sitStandDesks, curvedScreens, barista, tableTennis, puttingGreen, climbingWall, napPods, terrace
    case ledWall, frostedGlass, coffeeDrone, court, aquarium, karaoke, podcast
    case vrPods, slide, upperFloor

    public var id: String { rawValue }

    /// How the page lists them.
    public enum Group: CaseIterable, Sendable {
        case furniture, tech, gym, play, rooms

        public var title: String {
            switch self {
            case .furniture: "Furniture"
            case .tech: "Tech"
            case .gym: "Gym"
            case .play: "Play zone"
            case .rooms: "Rooms"
            }
        }

        public var perks: [Perk] {
            switch self {
            case .furniture: [.sitStandDesks, .curvedScreens]
            case .tech: [.ledWall, .barista, .coffeeDrone, .frostedGlass, .vrPods]
            case .gym: [.machines, .boxingBag, .climbingWall]
            case .play:
                [
                    .arcadeRow, .pool, .tableTennis, .foosball, .puttingGreen, .court, .karaoke, .aquarium, .napPods,
                    .slide,
                ]
            case .rooms: [.pantry, .phoneRow, .podcast, .terrace, .upperFloor]
            }
        }
    }

    public var title: String {
        switch self {
        case .machines: "Extra gym machines"
        case .boxingBag: "Boxing bag"
        case .arcadeRow: "Extra arcade cabinets"
        case .pool: "Pool table"
        case .foosball: "Foosball"
        case .pantry: "Pantry"
        case .phoneRow: "Phone booth row"
        case .sitStandDesks: "Sit-stand desks"
        case .curvedScreens: "Curved screens"
        case .barista: "Robot barista"
        case .tableTennis: "Table tennis"
        case .puttingGreen: "Putting green"
        case .climbingWall: "Climbing wall"
        case .napPods: "Nap pods"
        case .terrace: "Roof terrace"
        case .ledWall: "LED wall"
        case .frostedGlass: "Meeting glass that frosts"
        case .coffeeDrone: "Coffee drone"
        case .court: "Half court"
        case .aquarium: "Aquarium"
        case .karaoke: "Karaoke booth"
        case .podcast: "Podcast booth"
        case .vrPods: "VR pods"
        case .slide: "Slide"
        case .upperFloor: "Second floor of desks"
        }
    }

    /// Where it goes, in one line.
    public var detail: String {
        switch self {
        case .machines: "Two treadmills and two rowers, beside the ones that are always there"
        case .boxingBag: "In the gym"
        case .arcadeRow: "Five, beside the three that are always there"
        case .pool, .foosball, .tableTennis, .puttingGreen: "In the play zone"
        case .pantry: "Beside the kitchen"
        case .phoneRow: "Three booths along the glass wall"
        case .sitStandDesks: "Every desk gets a motor"
        case .curvedScreens: "One wide screen at every desk"
        case .barista: "Behind the coffee bar"
        case .climbingWall: "On the gym's brick wall"
        case .napPods: "Four pods on the wing's mezzanine"
        case .terrace: "On the roof above the back mezzanine, by the lift"
        case .ledWall: "Your live Task board, large, in the hub"
        case .frostedGlass: "The meeting room turns milky while a meeting runs"
        case .coffeeDrone: "Brings a cup to whoever has worked longest without a break"
        case .court: "A basket and half a court in the gym"
        case .aquarium: "Between the play zone and the gym; it glows at night"
        case .karaoke: "On the wing's mezzanine"
        case .podcast: "Under the back mezzanine"
        case .vrPods: "Two pods in the training room"
        case .slide: "From the wing's mezzanine down to the play zone"
        case .upperFloor: "Eight desks for people, over the spare bay"
        }
    }

    /// Whether it comes in by the garage's roller door; everything else comes with the crane.
    public var comesByDoor: Bool { Wing.things.contains { $0.perk == self && $0.zone != .deck } }
}
