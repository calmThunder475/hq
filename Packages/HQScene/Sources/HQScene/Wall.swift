import CoreGraphics
import Foundation
import HQBuilding
import RealityKit

/// The things that stand for something real: parcels in the outbox, lights in the server room, cards on the Shipped wall.
/// There are always exactly as many as the scene says.
@MainActor final class Wall {
    static let height = 5.6
    let root = Entity()
    private let pieces: Pieces
    private(set) var parcels: [String: Entity] = [:]
    private(set) var lights: [ModelEntity] = []
    private(set) var cards: [String: Entity] = [:]
    private var shown: OfficeScene?
    private let more = Entity()
    /// The card that is being hung, and how far it still has to come down.
    private var hanging: (card: Entity, left: Double)?
    private lazy var statuses: [OfficeScene.Run.Status: PhysicallyBasedMaterial] = [
        .running: pieces.glow("5E9A4E", 2.2), .waiting: pieces.glow("FFAE2E", 2.2), .failed: pieces.glow("F0523E", 2.2),
    ]

    init(_ pieces: Pieces) {
        self.pieces = pieces
        root.addChild(more)
    }

    /// Six on top, where the overview sees them, and six on the shelf below.
    static func place(parcel index: Int) -> (point: Point, height: Double) {
        let box = FloorPlan.Place.outbox.box
        let wide = (box.far - box.near) / 6
        return (
            Point(FloorPlan.Place.outbox.center.x, box.near + wide * (Double(index % 6) + 0.5)),
            index < 6 ? 1.44 : 0.9
        )
    }

    /// Two rows of twelve on the brick, newest first.
    static func place(card index: Int) -> Vec {
        let box = FloorPlan.Place.shipped.box, wide = (box.right - box.left) / 12
        return Vec(
            Point(box.left + wide * (Double(index % 12) + 0.5), FloorPlan.long - 0.27),
            height + 0.03 + (index < 12 ? 0.62 : 0))
    }

    /// The racks' own small lights, from the left, top row first.
    static func place(light index: Int) -> Vec {
        let middle = FloorPlan.Place.server.center
        let rack = index % 6, row = index / 6 % 10, column = index / 60
        return Vec(
            Point(middle.x - 0.53, middle.y + (Double(rack) - 2.5) * 0.92 + Double(column) * 0.09 - 0.24),
            1.9 - Double(row) * 0.19)
    }

    func update(_ scene: OfficeScene, animated: Bool) {
        guard scene != shown else { return }
        let before = shown
        shown = scene
        if before?.parcels != scene.parcels { putParcels(scene) }
        if before?.lights != scene.lights { putLights(scene.lights) }
        if before?.wall != scene.wall { putCards(scene.wall, animated: animated && before != nil) }
    }

    private func putParcels(_ scene: OfficeScene) {
        parcels.values.forEach { $0.removeFromParent() }
        parcels = [:]
        let shelf = scene.shelf
        for (index, item) in shelf.parcels.enumerated() {
            let entity = pieces.copy("parcel"), place = Self.place(parcel: index)
            entity.position = Vec(place.point, place.height)
            entity.orientation = simd_quatf(turn: -90)
            root.addChild(entity)
            parcels[item.id] = entity
        }
        more.children.forEach { $0.removeFromParent() }
        guard shelf.more > 0, let mesh = try? sign("+\(shelf.more)") else { return }
        let place = Self.place(parcel: 11)
        mesh.position = Vec(place.point, place.height + 0.05)
        mesh.orientation = simd_quatf(turn: 90)
        more.addChild(mesh)
    }

    private func sign(_ text: String) throws -> ModelEntity {
        let mesh = MeshResource.generateText(
            text, extrusionDepth: 0.005, font: .systemFont(ofSize: 0.24, weight: .bold))
        return ModelEntity(mesh: mesh, materials: [pieces.flat("2D3130")])
    }

    private func putLights(_ states: [OfficeScene.Run.Status]) {
        lights.forEach { $0.removeFromParent() }
        lights = states.enumerated().map { index, status in
            let light = ModelEntity(
                mesh: .generateBox(width: 0.012, height: 0.05, depth: 0.05),
                materials: [statuses[status] ?? pieces.flat("5E9A4E")])
            light.position = Self.place(light: index)
            root.addChild(light)
            return light
        }
    }

    private func putCards(_ wall: [OfficeScene.Shipped], animated: Bool) {
        let isNew = wall.first.map { cards[$0.id] == nil } ?? false
        cards.values.forEach { $0.removeFromParent() }
        cards = [:]
        hanging = nil
        for (index, goal) in wall.enumerated() {
            let entity = pieces.copy("card")
            entity.position = Self.place(card: index)
            let date = goal.date.formatted(.dateTime.day().month(.abbreviated).year())
            if let image = Pictures.card(goal.title, date) {
                let face = ModelEntity(
                    mesh: .generatePlane(width: 0.5, height: 0.4), materials: [Self.paper(image, pieces)])
                face.position = Vec(0, 0.23, 0.024)
                entity.addChild(face)
            }
            root.addChild(entity)
            cards[goal.id] = entity
            if index == 0, isNew, animated { hanging = (entity, 1) }
        }
    }

    private static func paper(_ image: CGImage, _ pieces: Pieces) -> PhysicallyBasedMaterial {
        var material = pieces.flat("FFFFFF", 0.7)
        if let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            material.baseColor = .init(texture: .init(texture))
        }
        return material
    }

    var isMoving: Bool { hanging != nil }

    /// The crane lowers the new card to its place; returns how far the crane has come out to the wall, 0 to 1.
    func step(_ seconds: Double) -> Double {
        guard var now = hanging else { return 0 }
        now.left = max(0, now.left - seconds / 3)
        let share = 1 - now.left, down = min(1, share / 0.7)
        now.card.position = Self.place(card: 0) + Vec(0, Float((1 - down * down * (3 - 2 * down)) * 1.4), 0)
        hanging = now.left > 0 ? now : nil
        return sin(share * .pi)
    }
}
