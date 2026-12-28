import CoreGraphics
import Foundation
import HQBuilding
import RealityKit

/// The robots' lanes: worn paint on the concrete. The lines beside a moving robot glow a little; at rest nothing does.
@MainActor final class Lanes {
    let root = Entity()
    private let pieces: Pieces
    private var marks: [FloorPlan.LaneMark] = []
    private var rows = 0
    private var lit: [Int: Entity] = [:]
    private var glows: [Int: Entity] = [:]
    /// Which marks glow now; tests read it.
    var glowing: [FloorPlan.LaneMark] { lit.keys.sorted().map { marks[$0] } }
    private lazy var glow: PhysicallyBasedMaterial = {
        var material = pieces.glow("9FE0D4", 0.75)
        material.blending = .transparent(opacity: 0.7)
        return material
    }()

    init(_ pieces: Pieces) { self.pieces = pieces }

    func paint(rows: Int) {
        root.children.forEach { $0.removeFromParent() }
        (lit, glows, self.rows) = ([:], [:], rows)
        marks = FloorPlan.laneMarks(rows: rows)
        root.addChild(Meshes.entity(marks.map { Meshes.ribbon($0.line, FloorPlan.paint, 0.004) }, Self.worn(pieces)))
    }

    /// Lights the lines beside each of these robots.
    func light(_ robots: [Point]) {
        let near = root.isEnabled ? robots.filter { FloorPlan.isOnLane($0, rows: rows) } : []
        let wanted = Set(
            near.isEmpty
                ? [] : marks.indices.filter { index in near.contains { $0.distance(to: marks[index].middle) < 1.1 } })
        for (index, entity) in lit where !wanted.contains(index) {
            entity.isEnabled = false
            lit[index] = nil
        }
        for index in wanted where lit[index] == nil {
            let entity = glows[index] ?? Meshes.entity([Meshes.ribbon(marks[index].line, FloorPlan.paint, 0.006)], glow)
            if glows[index] == nil {
                glows[index] = entity
                root.addChild(entity)
            }
            entity.isEnabled = true
            lit[index] = entity
        }
    }

    /// A soft grey-teal with the concrete showing through where wheels have worn it.
    private static func worn(_ pieces: Pieces) -> any RealityKit.Material {
        var material = pieces.flat("7B918D", 0.75)
        let image = Pictures.draw(512, 512) { context in
            context.setFillColor(CGColor(gray: 0.82, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
            var seed: UInt64 = 7
            func next() -> Double {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Double(seed >> 33) / Double(1 << 31)
            }
            for _ in 0..<2600 {
                context.setFillColor(CGColor(gray: 0.2 + 0.5 * next(), alpha: 0.8))
                let wide = 1 + 5 * next()
                context.fillEllipse(in: CGRect(x: 512 * next(), y: 512 * next(), width: wide, height: wide * 0.8))
            }
        }
        if let image, let texture = try? TextureResource(image: image, options: .init(semantic: .raw)) {
            material.blending = .transparent(opacity: .init(scale: 0.95, texture: .init(texture)))
        }
        return material
    }
}
