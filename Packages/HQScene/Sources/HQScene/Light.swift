import AppKit
import Foundation
import HQBuilding
import RealityKit

/// The sun by the owner's clock, the sky's light, and at night the lamps over whoever still works. No weather.
@MainActor final class Light {
    let root = Entity()
    private let sun = Entity()
    private var lamps: [Entity] = []
    private var skies: [Int: EnvironmentResource] = [:]
    private(set) var phase = -1

    /// The sky at noon, whatever the hour.
    var day: EnvironmentResource? { skies[8] }

    /// The sky's light and its strength, for the renderer.
    private(set) var sky: EnvironmentResource?
    private(set) var strength: Float = 0
    private(set) var backdrop = CGColor.hex("E4E3DF")

    static let lampCount = 32

    /// Lit every night, whoever is in: the galleries, the brick wall and the entrance.
    static let house: [Lamp] = [
        Lamp(place: Vec(Point(-16.8, 20), 10), power: 300_000, reach: 16, wide: 140),
        Lamp(place: Vec(Point(-16.8, 34), 10), power: 300_000, reach: 16, wide: 140),
        Lamp(place: Vec(Point(-16.8, 48), 10), power: 300_000, reach: 16, wide: 140),
        Lamp(place: Vec(Point(-6, 57.5), 11.5), power: 380_000, reach: 20, wide: 140),
        Lamp(place: Vec(Point(16, 57.5), 11.5), power: 380_000, reach: 20, wide: 140),
        Lamp(place: Vec(Point(-13.5, 4.5), 5.5), power: 110_000, reach: 13, wide: 130),
        Lamp(place: Vec(Point(-4.6, 2.8), 4.0), power: 70_000, reach: 9, wide: 120),
        Lamp(place: Vec(Point(16.5, 54.5), 4.7), power: 45_000, reach: 9, wide: 130),
        Lamp(place: Vec(Point(-8, 54.5), 4.7), power: 45_000, reach: 9, wide: 130),
        // The garage's showroom lights, two cars each.
        Lamp(place: Vec(Point(31.8, 3.2), 6.0), power: 110_000, reach: 10, wide: 96),
        Lamp(place: Vec(Point(31.8, 9.5), 6.0), power: 110_000, reach: 10, wide: 96),
        // The play zone and the gym.
        Lamp(place: Vec(Point(34, 22), 8.0), power: 330_000, reach: 15, wide: 130),
        Lamp(place: Vec(Point(33.5, 47), 8.0), power: 330_000, reach: 15, wide: 130),
    ]

    init() {
        root.addChild(sun)
        for _ in 0..<Self.lampCount {
            let lamp = Entity()
            lamp.isEnabled = false
            root.addChild(lamp)
            lamps.append(lamp)
        }
    }

    /// Skies for night, for a low sun and for full day are made once, and the nearest one is used.
    func prepare() async {
        let night: [Vec] = [Vec(0.36, 0.32, 0.29), Vec(0.50, 0.37, 0.25)]
        let golden: [Vec] = [Vec(0.72, 0.76, 0.88), Vec(0.86, 0.66, 0.46)]
        let noon: [Vec] = [Vec(0.86, 0.92, 0.98), Vec(0.72, 0.70, 0.66)]
        for step in 0...8 {
            let share = Float(step < 4 ? step : step - 4) / 4
            let (from, goal) = step < 4 ? (night, golden) : (golden, noon)
            let colours = zip(from, goal).map { blend($0, $1, share) }
            guard let image = Self.picture(colours[0], colours[1]) else { continue }
            skies[step] = try? await EnvironmentResource(equirectangular: image)
        }
    }

    private static func picture(_ above: Vec, _ below: Vec) -> CGImage? {
        Pictures.draw(64, 32) { context in
            for row in 0..<32 {
                let share = Float(row) / 31  // the first row is the lowest
                let colour = blend(below, above, max(0, min(1, (share - 0.25) * 4)))
                context.setFillColor(
                    CGColor(srgbRed: Double(colour.x), green: Double(colour.y), blue: Double(colour.z), alpha: 1))
                context.fill(CGRect(x: 0, y: row, width: 64, height: 1))
            }
        }
    }

    func set(_ daylight: Daylight, front: Double) {
        let day = Float(daylight.day), golden = Float(daylight.golden), way = daylight.toSun
        phase = day < 1 ? Int((day * 4).rounded()) : 4 + Int(((1 - golden) * 4).rounded())
        sky = skies[phase]
        strength = 2.2 - 2.3 * day
        let white = Vec(1, 0.95, 0.86), warm = Vec(1, 0.72, 0.44), moon = Vec(0.56, 0.66, 0.85)
        let tint = blend(moon, blend(white, warm, golden), min(1, day * 3))
        let power = 260 * (1 - day) + day * (5200 - 900 * golden)
        let colour = NSColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z), alpha: 1)
        sun.components.set(DirectionalLightComponent(color: colour, intensity: power))
        let middle = Vec(Float(FloorPlan.west + Wing.east) / 2, 0, Float(-30.6 - front / 2))
        let scale = Float(52 - front * 0.55)
        sun.components.set(
            DirectionalLightComponent.Shadow(
                shadowProjection: .fixed(zNear: 0.1, zFar: 185 - Float(front), orthographicScale: scale), depthBias: 2,
                cullMode: DirectionalLightComponent.Shadow.ShadowMapCullMode.none))
        let toSun =
            day > 0
            ? Vec(Float(way.east), Float(way.above), Float(-way.far)) : Vec(-0.35, 1.0, -0.5)
        sun.look(at: middle, from: middle + normalize(toSun) * 95, relativeTo: nil)
        func mix(_ from: Double, _ goal: Double) -> Double { from + (goal - from) * Double(day) }
        backdrop = CGColor(
            srgbRed: mix(34, 228) / 255, green: mix(37, 227) / 255, blue: mix(46, 223) / 255, alpha: 1)
    }

    struct Lamp: Equatable {
        var place: Vec
        var power: Float
        var reach: Float
        /// How wide it shines, in degrees.
        var wide: Float = 78
    }

    /// Pendants are on only where someone is; the nearest sixteen, the working ones first.
    func set(_ wanted: [Lamp], day: Double) {
        for (index, entity) in lamps.enumerated() {
            let isOn = index < wanted.count && day < 0.98
            entity.isEnabled = isOn
            guard isOn else { continue }
            let lamp = wanted[index]
            entity.components.set(
                SpotLightComponent(
                    color: NSColor(red: 1, green: 0.79, blue: 0.56, alpha: 1), intensity: lamp.power * Float(1 - day),
                    innerAngleInDegrees: 25, outerAngleInDegrees: lamp.wide, attenuationRadius: lamp.reach))
            entity.look(at: lamp.place - Vec(0, lamp.place.y, 0.01), from: lamp.place, relativeTo: nil)
        }
    }
}
