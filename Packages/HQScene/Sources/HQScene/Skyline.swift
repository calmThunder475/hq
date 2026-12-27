import AppKit
import HQBuilding
import RealityKit

/// The made-up city behind the roof terrace (owner change 15). It is there only for someone on the terrace.
@MainActor final class Skyline {
    let root = Entity()
    private var houses: [(entity: ModelEntity, depth: Float)] = []
    private var isDay: Bool?

    /// Three rows, the far ones paler, always the same.
    init() {
        let middle = Wing.terrace.center
        for row in 0..<3 {
            let count = 26 + row * 8, far = 75.0 + Double(row) * 38
            for index in 0..<count {
                let number = Double((index * 7919 + row * 104_729) % 1000) / 1000
                let other = Double((index * 6101 + row * 7907) % 1000) / 1000
                let turn = -15 + 210 * (Double(index) + 0.5 * number) / Double(count)
                let wide = 9 + 9 * other, high = 14 + 34 * number * number + Double(row) * 6
                let mesh = MeshResource.generateBox(
                    width: Float(wide), height: Float(high + 45), depth: Float(wide * 0.8))
                let house = ModelEntity(mesh: mesh)
                house.position = Vec(middle + Point.at(turn, far + 14 * other), (high - 45) / 2)
                house.orientation = simd_quatf(turn: turn - 90)
                root.addChild(house)
                houses.append((house, Float(row)))
            }
        }
        root.isEnabled = false
    }

    func show(_ isSeen: Bool, isDay: Bool) {
        if root.isEnabled != isSeen { root.isEnabled = isSeen }
        guard isSeen, isDay != self.isDay else { return }
        self.isDay = isDay
        let sky = isDay ? Vec(0.894, 0.89, 0.875) : Vec(0.078, 0.09, 0.114)
        let wall = isDay ? Vec(0.56, 0.60, 0.64) : Vec(0.12, 0.14, 0.18)
        let paints = (0..<3).map { row in
            Self.paint(blend(wall, sky, 0.12 + 0.3 * Float(row)), isDay: isDay)
        }
        for house in houses { house.entity.model?.materials = [paints[Int(house.depth)]] }
    }

    /// A wall with rows of windows: a little lighter by day, and at night some are lit.
    private static func paint(_ wall: Vec, isDay: Bool) -> UnlitMaterial {
        func colour(_ tone: Vec) -> CGColor {
            CGColor(srgbRed: Double(tone.x), green: Double(tone.y), blue: Double(tone.z), alpha: 1)
        }
        let image = Pictures.draw(128, 512) { context in
            context.setFillColor(colour(wall))
            context.fill(CGRect(x: 0, y: 0, width: 128, height: 512))
            for row in 0..<32 {
                for column in 0..<8 {
                    let isLit = !isDay && (row * 31 + column * 17) % 7 < 2
                    let window = isLit ? Vec(0.95, 0.76, 0.48) : blend(wall, Vec(1, 1, 1), isDay ? 0.16 : 0.05)
                    context.setFillColor(colour(isLit ? blend(wall, window, 0.7) : window))
                    context.fill(CGRect(x: 4 + column * 16, y: 4 + row * 16, width: 8, height: 9))
                }
            }
        }
        var material = UnlitMaterial(color: .gray)
        if let image, let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            material.color = .init(tint: .white, texture: .init(texture))
        }
        return material
    }
}
