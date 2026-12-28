import HQBuilding
import RealityKit

/// The wing with its garage, play zone and gym, and everything the owner can switch off (owner changes 15 and 18).
extension Hall {
    /// The rooms that look different with an item: put up again when the owner changes one.
    func putShell() {
        shell.forEach { $0.removeFromParent() }
        shell = ["inside", "wing"].map { name in
            let entity = put(name, Spot(Point(0, 0)), in: fixedRoot)
            entity.name = name
            furnish(entity)
            return entity
        }
        frost = nil
        guard building.perks.contains(.frostedGlass) else { return }
        let glass = put("frost", Spot(Point(0, 0)), in: fixedRoot)
        glass.isEnabled = false
        frost = glass
        shell.append(glass)
    }

    /// A model holds both the plain and the better things. Only the ones the office has stay in it.
    func furnish(_ entity: Entity) {
        let perks = building.perks
        var gone: Set<String> = [
            perks.contains(.ledWall) ? "boards" : "led", perks.contains(.sitStandDesks) ? "plain" : "motor",
        ]
        if entity.name == "inside" { gone = [perks.contains(.vrPods) ? "plain" : "vr"] }
        if perks.contains(.terrace) { gone.insert("noterrace") }
        if perks.contains(.aquarium) { gone.insert("noaquarium") }
        if perks.contains(.slide) { gone.insert("noslide") }
        entity.each { part in
            let base = part.name.split(separator: "_").first.map(String.init) ?? part.name
            if part !== entity, gone.contains(base) { leaving.append(part) }
        }
        leaving.forEach { $0.removeFromParent() }
        leaving = []
    }

    static let craneHome = FloorPlan.long - 3.1

    func setLift(_ height: Double) {
        lift.position = Vec(FloorPlan.Place.lift.center, height - 0.112 + FloorPlan.flat)
    }

    /// The spare bay's tape lights up while HR is looking for someone.
    func lightTape(_ isLit: Bool) {
        tape?.each { entity in
            guard let model = entity as? ModelEntity else { return }
            if tapeOff[entity] == nil { tapeOff[entity] = model.model?.materials ?? [] }
            model.model?.materials = isLit ? [pieces.glow("FFC98A", 1.5)] : tapeOff[entity] ?? []
        }
    }

    /// What the items that are new since `before` brought, piece by piece.
    func new(since before: Set<Perk>) -> [(entity: Entity, byDoor: Bool)] {
        Perk.allCases.filter { building.perks.contains($0) && !before.contains($0) }.flatMap { perk in
            (brought[perk] ?? []).map { ($0, perk.comesByDoor) }
        }
    }

    func putWing() {
        brought = [:]
        let perks = building.perks
        for thing in Wing.things(perks) {
            let entity = put(thing.model, thing.spot, height: FloorPlan.flat)
            if let perk = thing.perk { brought[perk, default: []].append(entity) }
            guard thing.id == "karaoke", let image = Pictures.karaoke() else { continue }
            entity.each { part in
                guard part.name.hasPrefix("_screen"), let screen = part as? ModelEntity else { return }
                screen.model?.materials = [pieces.picture(image, 0.8)]
            }
        }
        // A place is kept for what is still to come.
        let kept = Wing.tape(perks).map { thing -> [Point] in
            let box = thing.box
            return [
                Point(box.left, box.near), Point(box.right, box.near), Point(box.right, box.far),
                Point(box.left, box.far), Point(box.left, box.near),
            ]
        }
        let ground = zip(Wing.tape(perks), kept).filter { $0.0.zone != .deck }.map(\.1)
        let above = zip(Wing.tape(perks), kept).filter { $0.0.zone == .deck }.map(\.1)
        for (lines, height) in [(ground, 0.012), (above, FloorPlan.deck + 0.012)] {
            floor(.hall).addChild(
                Meshes.entity(lines.map { Meshes.ribbon($0, 0.07, height) }, pieces.flat("8FA3A0", 0.7)))
        }
        if perks.contains(.pantry) { brought[.pantry] = [put("pantry", Spot(Wing.pantry))] }
        if perks.contains(.phoneRow) { brought[.phoneRow] = Wing.moreBooths.map { put("booth", $0) } }
        if perks.contains(.barista) { brought[.barista] = [put("barista", Spot(Wing.barista))] }
        if perks.contains(.podcast) { brought[.podcast] = [put("podcast", Spot(Wing.podcast.center))] }
        if perks.contains(.terrace) { put("terrace", Spot(Point(0, 0)), in: floor(.roof)) }
    }
}
