import AppKit
import Foundation
import HQBuilding
import RealityKit

/// What the building stands in: a street at the front and one at the west side, pavement, the garage's forecourt, a few
/// trees, and the sky by the owner's clock (owner change 22). Large flat pieces and simple trees, so that it costs little.
@MainActor final class Outside {
    let root = Entity()
    private let pieces: Pieces
    private var ground = Entity()
    private let sky = ModelEntity(mesh: .generateSphere(radius: 420))
    private var skies: [Int: UnlitMaterial] = [:]
    private var phase = -1
    private struct Paint { let entity: Entity, colour: String, rough: Float }
    private var painted: [Paint] = []
    private var groundPhase = -1

    init(_ pieces: Pieces) {
        self.pieces = pieces
        sky.scale = Vec(-1, 1, 1)  // seen from inside
        sky.position = Vec(Point(4, 25), 0)
        sky.isEnabled = false
        root.addChild(sky)
    }

    /// Where the street begins, before the longest front.
    static let pavement = 7.0, street = 7.5

    func lay(front: Double) {
        ground.removeFromParent()
        ground = Entity()
        root.addChild(ground)
        (painted, groundPhase) = ([], -1)
        let west = FloorPlan.west, east = Wing.east, long = FloorPlan.long
        let kerb = front - Self.pavement, far = kerb - Self.street, side = west - 10, beyond = side - Self.street
        func put(_ parts: [MeshDescriptor], _ colour: String, _ rough: Float = 0.9) {
            let entity = Meshes.entity(parts, pieces.flat(colour, rough))
            painted.append(Paint(entity: entity, colour: colour, rough: rough))
            ground.addChild(entity)
        }
        put([Meshes.box(-300, -300, 320, 320, -0.09)], "7C8A69")
        // The pavement round the building, and the one over the street.
        put(
            [
                Meshes.box(side, kerb, east + 5, long + 5, -0.05), Meshes.box(-300, far - 3, 320, far, -0.05),
                Meshes.box(beyond - 3, far, beyond, 320, -0.05),
            ], "A3A098")
        put([Meshes.box(-300, far, 320, kerb, -0.045), Meshes.box(beyond, kerb, side, 320, -0.045)], "53585B")
        var dashes: [MeshDescriptor] = []
        for index in 0..<40 {
            let x = side + 6 + Double(index) * 7, y = kerb + 6 + Double(index) * 7
            dashes.append(Meshes.box(x, (kerb + far) / 2 - 0.08, x + 3, (kerb + far) / 2 + 0.08, -0.04))
            dashes.append(Meshes.box((side + beyond) / 2 - 0.08, y, (side + beyond) / 2 + 0.08, y + 3, -0.04))
        }
        // The garage's forecourt, with two empty bays, and the way to the HQ door.
        let (left, right) = (Wing.roller.left - 1.4, Wing.roller.right + 1.4)
        put(
            [Meshes.box(left, kerb, right, -0.3, -0.035), Meshes.box(side, 0.8, west - 0.2, 4.7, -0.035)],
            "8F887A")
        for x in [left + 0.3, (left + right) / 2, right - 0.4] {
            dashes.append(Meshes.box(x, -6.4, x + 0.1, -1.2, -0.03))
        }
        put(dashes, "D6D2C6")
        var trees: [Point] = []
        for index in 0..<9 { trees.append(Point(west - 6, front - 2 + Double(index) * (long - front + 4) / 8)) }
        for index in 0..<8 { trees.append(Point(west - 6 + Double(index) * 11.5, far - 1.6)) }
        for index in 0..<6 { trees.append(Point(east + 8 + Double(index % 2) * 2, 4 + Double(index) * 11)) }
        for index in 0..<7 { trees.append(Point(-14 + Double(index) * 10, long + 9 + Double(index % 3) * 2)) }
        for (index, place) in trees.enumerated() where place.distance(to: Point(west - 6, 2.7)) > 3 {
            let tree = pieces.copy("streettree_\(index % 2)")
            tree.position = Vec(place, -0.05)
            tree.orientation = simd_quatf(turn: Double(index * 67 % 360))
            tree.scale = Vec(repeating: 0.9 + 0.25 * Float(index * 31 % 10) / 10)
            ground.addChild(tree)
        }
        for index in 0..<5 {
            let lamp = pieces.copy("streetlamp")
            lamp.position = Vec(Point(west - 2 + Double(index) * 17, kerb + 0.6), -0.05)
            lamp.orientation = simd_quatf(turn: 180)
            ground.addChild(lamp)
        }
    }

    /// From inside the sky is there; the overview looks down and sees only the ground.
    func show(sky isSeen: Bool, phase: Int) {
        if sky.isEnabled != isSeen { sky.isEnabled = isSeen }
        paintGround(phase)
        guard isSeen, phase != self.phase else { return }
        self.phase = phase
        if skies[phase] == nil { skies[phase] = Self.paint(phase) }
        if let paint = skies[phase] { sky.model?.materials = [paint] }
    }

    /// After dark the ground is dim and cool, so that the warm hall stands out from it.
    private func paintGround(_ phase: Int) {
        let next = min(phase, 4)
        guard next != groundPhase else { return }
        groundPhase = next
        for part in painted {
            part.entity.components[ModelComponent.self]?.materials = [
                pieces.flat(Self.dimmed(part.colour, Float(next) / 4), part.rough)
            ]
        }
    }

    static func dimmed(_ colour: String, _ day: Float) -> String {
        let value = Int(colour, radix: 16) ?? 0, night: [Float] = [0.38, 0.42, 0.55]
        return zip([16, 8, 0], night).map { shift, least in
            String(format: "%02X", Int((Float(value >> shift & 255) * (least + (1 - least) * day)).rounded()))
        }.joined()
    }

    /// The colours overhead and at the horizon: 0 is night, 4 a low sun, 8 full day.
    static func colours(_ phase: Int) -> (above: Vec, horizon: Vec) {
        let night = (above: Vec(0.05, 0.07, 0.13), horizon: Vec(0.17, 0.18, 0.24))
        let golden = (above: Vec(0.44, 0.55, 0.72), horizon: Vec(0.95, 0.75, 0.55))
        let noon = (above: Vec(0.38, 0.60, 0.86), horizon: Vec(0.83, 0.90, 0.95))
        let share = Float(phase < 4 ? phase : phase - 4) / 4
        let (from, goal) = phase < 4 ? (night, golden) : (golden, noon)
        return (blend(from.above, goal.above, share), blend(from.horizon, goal.horizon, share))
    }

    private static func paint(_ phase: Int) -> UnlitMaterial {
        let (above, horizon) = colours(phase)
        let image = Pictures.draw(8, 256) { context in
            for row in 0..<256 {
                let height = max(0, Float(row) / 128 - 1)  // the upper half is over the horizon
                let colour = blend(horizon, above, min(1, sqrt(height) * 1.25))
                context.setFillColor(
                    CGColor(srgbRed: Double(colour.x), green: Double(colour.y), blue: Double(colour.z), alpha: 1))
                context.fill(CGRect(x: 0, y: row, width: 8, height: 1))
            }
        }
        var material = UnlitMaterial(color: .gray)
        if let image, let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            material.color = .init(tint: .white, texture: .init(texture))
        }
        material.faceCulling = .none
        return material
    }
}
