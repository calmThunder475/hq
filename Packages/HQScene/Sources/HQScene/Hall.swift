import Foundation
import HQBuilding
import RealityKit

/// The building and its furniture, put up from a `Building`: the starting hall, what it has grown, and a chair or a dock
/// at every desk that is taken.
@MainActor final class Hall {
    let root = Entity()
    let pieces: Pieces
    private(set) var building: Building
    /// Everything that depends on the building; put up again when it changes.
    private var grown = Entity()
    private(set) var desks: [String: Desk] = [:]
    /// The far gallery's rooms, stair, and so on: they never change.
    private let fixed = Entity()
    let lift: Entity
    let crane: Entity
    /// The pieces each item put up.
    var brought: [Perk: [Entity]] = [:]
    let hour: Entity
    let minute: Entity
    private var floors: [Deck: Entity] = [:]
    private(set) var tape: Entity?
    let lanes: Lanes
    let outside: Outside
    var tapeOff: [Entity: [any RealityKit.Material]] = [:]
    private var hubScreens: [Entity] = []
    private var decision: String?
    /// Rooms whose furniture depends on the items.
    var shell: [Entity] = []
    /// The meeting room's milky glass, drawn only while a meeting runs.
    var frost: Entity?
    let fixedRoot: Entity
    var leaving: [Entity] = []
    private var isInside: Bool?
    private var isClockLit = false
    private var dial: [any RealityKit.Material]?
    private(set) var pendants: [String: Entity] = [:]
    /// What shines in them at night.
    private var bulbs: [Entity] = []
    private lazy var bulb = MeshResource.generateCylinder(height: 0.012, radius: 0.74)
    private lazy var shine = pieces.glow("FFDDAA", 3.2)
    let doors = GlassDoors(), trifles = Trifles()
    var read: [ObjectIdentifier: MeshShapes] = [:]

    /// One desk: its screens, and the chair that is tucked in while nobody sits there.
    struct Desk {
        let zone: String
        let spot: Spot
        let screens: [ModelEntity]
        let kind: Pictures.Work
        let chair: Entity?
        let lamp: Entity
        /// How much higher than a normal desk it is.
        let raise: Double
    }

    /// The one accent colour of each department, as DESIGN.md names them.
    nonisolated static let accents: [Department: String] = [
        .leadership: "33415C", .product: "5F8A5B", .design: "82639E", .engineering: "3F6C94", .data: "3C8983",
        .business: "85873F", .marketing: "B2587A", .people: "86A2BA",
    ]
    static let hubHeight = FloorPlan.hubHeight

    init(_ building: Building, _ pieces: Pieces) {
        self.building = building
        self.pieces = pieces
        fixedRoot = fixed
        lanes = Lanes(pieces)
        outside = Outside(pieces)
        lift = pieces.copy("platform")
        crane = pieces.copy("crane")
        hour = pieces.copy("hour")
        minute = pieces.copy("minute")
        for entity in [fixed, lanes.root, outside.root] { root.addChild(entity) }
        root.addChild(grown)
        putFixed()
        putGrown()
    }

    func rebuild(_ next: Building) {
        guard next != building else { return }
        let isChanged = next.perks != building.perks
        building = next
        if isChanged { putShell() }
        grown.removeFromParent()
        grown = Entity()
        root.addChild(grown)
        putGrown()
        let inside = isInside
        isInside = nil
        if let inside { show(inside: inside) }
        if isChanged { showDecision(decision) }
    }

    /// A piece on the floor plan.
    @discardableResult
    func put(_ name: String, _ spot: Spot, height: Double = 0, in parent: Entity? = nil) -> Entity {
        let entity = pieces.copy(name)
        entity.position = Vec(spot.point, spot.deck.height + height)
        entity.orientation = simd_quatf(turn: spot.facing)
        (parent ?? floor(spot.deck)).addChild(entity)
        return entity
    }

    /// What stands on a level of its own is kept together, so that the overview can leave it out.
    func floor(_ deck: Deck) -> Entity {
        guard deck > .gallery else { return grown }
        if let known = floors[deck] { return known }
        let floor = Entity()
        grown.addChild(floor)
        floors[deck] = floor
        return floor
    }

    func show(_ level: Deck, _ isShown: Bool) {
        if let floor = floors[level], floor.isEnabled != isShown { floor.isEnabled = isShown }
    }

    private func putFixed() {
        put("building", Spot(Point(0, 0)), in: fixed)
        putShell()
        for car in Wing.cars { put("car_" + car.name, car.spot, height: 0.004, in: fixed) }
        let places: [(String, FloorPlan.Place)] = [
            ("charging", .charging), ("server_room", .server), ("balcony", .balcony), ("unpacking", .unpacking),
            ("care", .care), ("reception", .reception),
        ]
        for (name, place) in places {
            put(name, Spot(place.center, deck: place.upstairs ? .gallery : .hall), in: fixed)
        }
        put("outbox", Spot(FloorPlan.Place.outbox.center, facing: -90), in: fixed)
        put("mat", Spot(Point(FloorPlan.west + 1.6, 2.8)), height: 0.0045, in: fixed)
        put(
            "shipped", Spot(Point(FloorPlan.Place.shipped.center.x, FloorPlan.long - 0.2)), height: Wall.height,
            in: fixed)
        for entity in [lift, crane, hour, minute] { fixed.addChild(entity) }
        crane.position = Vec(Point(0, Self.craneHome))
        let clock = Vec(Point(FloorPlan.clock.x, FloorPlan.long + 0.04), FloorPlan.clockHeight)
        (hour.position, minute.position) = (clock, clock + Vec(0, 0, 0.02))
        setLift(0)
        hubScreens = []
    }

    // MARK: What grows

    private func putGrown() {
        (desks, pendants, floors, bulbs) = ([:], [:], [:], [])
        trifles.clear()
        grown.addChild(Meshes.ground(rows: building.rows, pieces))
        lanes.paint(rows: building.rows)
        outside.lay(front: building.front)
        for row in 0..<building.rows {
            // The model is one 6.8 m bay; a row of floors is a step long.
            let bay = put("bay", Spot(Point(0, -Double(row + 1) * FloorPlan.step)))
            bay.scale.z = Float(FloorPlan.step / FloorPlan.bay)
        }
        for name in ["front", "front_cut", "front_shade"] {  // the near wall stands before the last bay
            fixed.part(name)?.setPosition(Vec(0, 0, Float(-building.front)), relativeTo: fixed)
        }
        for index in 1..<max(1, FloorPlan.charging(rows: building.rows).count) {
            put("charging", Spot(FloorPlan.charging(rows: building.rows)[index]))
        }
        for level in building.levels {
            // Open where the lift comes up, and over the terrace.
            let shaft = FloorPlan.Place.lift.box, height = level.height - 0.002
            let hasTerrace = building.perks.contains(.terrace)
            let slabs =
                hasTerrace
                ? [Meshes.box(FloorPlan.west, 0, FloorPlan.east, Wing.terrace.near, height)]
                : [
                    Meshes.box(FloorPlan.west, 0, FloorPlan.east, shaft.near, height),
                    Meshes.box(FloorPlan.west, shaft.near, shaft.left, shaft.far, height),
                    Meshes.box(shaft.right, shaft.near, FloorPlan.east, shaft.far, height),
                    Meshes.box(FloorPlan.west, shaft.far, FloorPlan.east, FloorPlan.long, height),
                ]
            let floor = Meshes.entity(slabs, pieces.material("planks"))
            self.floor(level).addChild(floor)
        }
        putWing()
        for zone in FloorPlan.zones where zone.id != "spare" { putZone(zone.id, zone.cell, "zone_" + zone.id) }
        for extra in building.extras {
            putZone(
                extra.id, extra.cell, extra.cell == Wing.upper ? "zone_upper" : "zone_" + building.model(of: extra.id))
        }
        for zone in building.staffedZones { putDesks(zone) }
        doors.put(building.doors) { put("glassdoor", $0.spot, height: 0.01) }
        let hub = grown.findEntity(named: "zone_hub"), isWall = building.perks.contains(.ledWall)
        hubScreens = (isWall ? (3..<8).map { "led_screen\($0)" } : (0..<3).map { "boards_screen\($0)" })
            .compactMap { hub?.part($0) }
    }

    private func putZone(_ id: String, _ cell: FloorPlan.Cell, _ name: String) {
        let entity = put(name, Spot(cell.center, deck: cell.deck))
        entity.name = name
        furnish(entity)
        if id == "spare" || (building.spare?.id == id) {
            tape = entity.part("tape")
            tapeOff = [:]
        }
        // Under the second floor there is no room for a lamp on a cord.
        if building.perks.contains(.upperFloor), cell == FloorPlan.Cell(2, 0) { return }
        let pendant = put("pendant", Spot(cell.center, deck: cell.deck))
        pendant.name = "sign_pendant"  // only the walk-in view draws it
        pendants[id] = pendant
        let light = ModelEntity(mesh: bulb, materials: [shine])
        light.position.y = 4.375
        light.isEnabled = isClockLit
        pendant.addChild(light)
        bulbs.append(light)
    }

    private func putDesks(_ zone: String) {
        guard let seats = building.seats[zone], let department = building.department(of: zone)
        else { return }
        let isHub = zone == "hub", raise = isHub ? Self.hubHeight : FloorPlan.flat
        for (seat, taken) in seats.enumerated() {
            guard let id = taken, let desk = building.desk(of: id) else { continue }
            let spot = desk.spot, top = 0.74 + raise + desk.raise
            let fixture = building.fixture(zone, seat)
            var screens: [ModelEntity] = []
            let isWide = building.perks.contains(.curvedScreens), two = department == .engineering && !isWide
            for side in two ? [-1.0, 1] : [0] {
                let monitor = put(
                    isWide ? "curved_screen" : "desk_screen", spot.offset(side * 0.32, 0.36, turn: -side * 9),
                    height: top)
                monitor.each {
                    if $0.name.hasPrefix("_screen"), let model = $0 as? ModelEntity { screens.append(model) }
                }
            }
            var chair: Entity?
            if fixture == .chair {
                chair =
                    desk.raise > 0
                    ? put("stool", spot.offset(0.72, -0.3), height: raise)
                    : put(isHub ? "chair_lead" : "chair", spot, height: raise)
                let number = Roster.all.firstIndex { $0.role == building.workers[id]?.role } ?? seat
                trifles.add(put("clutter_\(number % 6)", spot, height: top))
            } else {
                put("dock_" + department.rawValue, spot, height: raise)
            }
            trifles.add(put("deskplant_\(seat % 3)", spot.offset(0.62, 0.32), height: top))
            let lamp = put("desklamp", spot.offset(-0.62, 0.3, turn: -30), height: top)
            lamp.isEnabled = false
            let kind: Pictures.Work =
                switch department {
                case .engineering: .code
                case .data, .business: .chart
                default: .doc
                }
            desks[id] = Desk(
                zone: zone, spot: spot, screens: screens, kind: kind, chair: chair, lamp: lamp, raise: desk.raise)
        }
    }

    // MARK: What changes
}

extension Hall {
    func showBoards(_ boards: [Board]) {
        let isWall = building.perks.contains(.ledWall)
        let images = isWall ? Pictures.wall(boards) : boards.map(Pictures.board)
        for (screen, picture) in zip(hubScreens, images) {
            guard let image = picture else { continue }
            screen.each { ($0 as? ModelEntity)?.model?.materials = [pieces.picture(image, 0.9)] }
        }
    }

    func showDecision(_ text: String?) {
        decision = text
        fixed.findEntity(named: "inside")?.each { entity in
            guard entity.name.hasPrefix("_screen"), let model = entity as? ModelEntity else { return }
            let image = text.flatMap(Pictures.decision)
            model.model?.materials = [image.map { pieces.picture($0, 0.9) } ?? pieces.material("screen")]
        }
    }

    /// Hands of the clock, seen from the hall.
    func setClock(_ hours: Double, isLit: Bool) {
        if isLit != isClockLit {
            isClockLit = isLit
            bulbs.forEach { $0.isEnabled = isLit }
            fixed.each { entity in
                guard entity.name.hasPrefix("dial") || entity.parent?.name.hasPrefix("dial") == true,
                    let model = entity.components[ModelComponent.self]
                else { return }
                if dial == nil { dial = model.materials }
                var next = model
                next.materials =
                    isLit ? model.materials.map { _ in pieces.glow("F3E9D6", 0.85) } : dial ?? model.materials
                entity.components.set(next)
            }
        }
        let turn = { (share: Double) in simd_quatf(angle: Float(-share * 2 * .pi), axis: Vec(0, 0, 1)) }
        hour.orientation = turn((hours / 12).truncatingRemainder(dividingBy: 1))
        minute.orientation = turn(hours.truncatingRemainder(dividingBy: 1))
    }

    /// The whole building inside; from above no roof, no near walls.
    func show(inside: Bool) {
        guard inside != isInside else { return }
        isInside = inside
        root.each { entity in
            let name = entity.name
            if name.contains("_cut") {
                entity.isEnabled = inside
            } else if name.contains("_shade") {
                entity.isEnabled = !inside
            } else if name.hasPrefix("sign") {
                entity.isEnabled = inside
            }
        }
    }
}
