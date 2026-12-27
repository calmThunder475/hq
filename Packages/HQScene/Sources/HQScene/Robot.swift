import Foundation
import HQBuilding
import RealityKit

/// A toolbot: wheels, a mast that grows at a desk, its tool, two slim arms and a face that is its state.
@MainActor final class Robot: Placed, Body {
    enum Face: String, CaseIterable { case focused, thinking, blink, happy, ask, stuck, asleep, unknown, dark }

    /// How far a docked robot rises, so that its face and hands clear the desk.
    static let rise: Float = 0.27
    let top: Float
    var face: Vec { screen.position(relativeTo: root) }
    private let body: Entity
    private let mast: Entity?
    private let tray: Entity
    private let parcel: Entity
    private let screen: ModelEntity
    private var arms: [Arm] = []
    private var hands: [Vec] = []
    private let shoulder: Vec
    private let faces: [Face: PhysicallyBasedMaterial]
    private var shownFace: Face?
    /// Until a new robot is switched on, its screen is dark.
    var isOff = false

    /// Two rods and a hand.
    @MainActor private struct Arm {
        let upper: Entity, fore: Entity, hand: Entity
        static let long: Float = 0.2

        func set(_ from: Vec, _ elbow: Vec, _ end: Vec) {
            for (rod, start, stop) in [(upper, from, elbow), (fore, elbow, end)] {
                rod.position = start
                rod.orientation = simd_quatf(from: Vec(0, 1, 0), to: normalize(stop - start))
                rod.scale = Vec(1, distance(start, stop) / Self.long, 1)
            }
            hand.position = end
        }
    }

    init(_ worker: Worker, _ pieces: Pieces, _ faces: [Face: PhysicallyBasedMaterial]) {
        self.faces = faces
        let anchor = pieces.anchors[worker.role], start = anchor?.arms ?? [0.15, 0, 0.66]
        shoulder = Vec(start[0], start[2], -start[1])
        let spot = anchor?.face ?? [0, 0.14, 0.6]
        let model = pieces.copy("bot_" + worker.role)
        body = Entity()
        mast = model.part("mast")
        tray = pieces.copy("tray")
        parcel = pieces.copy("parcel")
        screen = ModelEntity(mesh: .generatePlane(width: 0.226, height: 0.108), materials: [])
        top = model.visualBounds(relativeTo: nil).max.y + 0.22
        super.init()
        root.addChild(model)
        root.addChild(body)
        if let upper = model.part("body") { body.addChild(upper, preservingWorldTransform: true) }
        // The plane looks along +z; the robot looks along -z.
        screen.position = Vec(spot[0], spot[2], -(spot[1] + 0.0175))
        screen.orientation = simd_quatf(turn: 180)
        body.addChild(screen)
        for entity in [tray, parcel] { body.addChild(entity) }
        for _ in 0..<2 {
            let arm = Arm(upper: pieces.copy("arm"), fore: pieces.copy("arm"), hand: pieces.copy("hand"))
            for part in [arm.upper, arm.fore, arm.hand] { body.addChild(part) }
            arms.append(arm)
        }
    }

    func show(_ figure: Figure, _ beat: Beat) {
        let waits = figure.doing.mark == .waiting && figure.isThere
        // A waiting robot bobs two centimetres, slowly.
        let bob = waits && !beat.still ? (1 + sin(beat.time * 2 * .pi / 2.8)) * 0.01 : 0
        place(figure, beat, lift: 0)
        let raised = figure.isAtTable ? Float(figure.seated) * (Self.rise + Float(beat.raise)) : 0
        // A robot has no neck: at a table it only nods, elsewhere all of it turns a little.
        let (turn, nod) = glance(figure, beat)
        body.orientation =
            simd_quatf(angle: figure.isAtTable ? 0 : turn * 0.6, axis: Vec(0, 1, 0))
            * simd_quatf(angle: nod * 0.4, axis: Vec(1, 0, 0))
        body.position.y = raised + Float(bob)
        mast?.scale.y = (0.1 + raised) / 0.36
        mast?.position.y = 0.2 * (1 - (0.1 + raised) / 0.36)
        let wanted = reach(figure, beat, raised)
        hands =
            hands.isEmpty || beat.still
            ? wanted : zip(hands, wanted).map { blend($0, $1, easing(8, beat.passed)) }
        for side in 0..<2 {
            let sign: Float = side == 0 ? -1 : 1
            arms[side].set(Vec(sign * shoulder.x, shoulder.y, shoulder.z), hands[side * 2], hands[side * 2 + 1])
        }
        let middle = (hands[1] + hands[3]) * 0.5
        tray.isEnabled = figure.load == .work
        tray.position = middle + Vec(0, 0.02, -0.04)
        if case .parcel = figure.load { parcel.isEnabled = true } else { parcel.isEnabled = false }
        parcel.position = middle + Vec(0, 0.0, -0.1)
        parcel.scale = Vec(repeating: 0.66)
        let next = expression(figure, beat)
        if next != shownFace, let material = faces[next] {
            screen.model?.materials = [material]
            shownFace = next
        }
    }

    /// Elbow and hand, left then right.
    private func reach(_ figure: Figure, _ beat: Beat, _ raised: Float) -> [Vec] {
        let wide = shoulder.x, high = shoulder.y, deep = shoulder.z
        func both(_ elbow: Vec, _ hand: Vec) -> [Vec] {
            [Vec(-elbow.x, elbow.y, elbow.z), Vec(-hand.x, hand.y, hand.z), elbow, hand]
        }
        let rest = both(Vec(wide + 0.07, high - 0.15, deep + 0.02), Vec(wide + 0.035, high - 0.29, deep - 0.07))
        let hold = both(Vec(wide + 0.07, high - 0.16, deep - 0.08), Vec(0.12, high - 0.1, -0.34))
        if figure.load != nil { return hold }
        if let gesture = figure.gesture, gesture != .lookAround {
            let sway = beat.still ? 0 : Float(sin(beat.time * 6)) * 0.03
            let raise = [Vec(wide + 0.16, high - 0.05, deep - 0.06), Vec(wide + 0.2 + sway, high + 0.27, deep - 0.18)]
            return gesture == .celebrate ? both(raise[0], raise[1]) : Array(rest[0...1]) + raise
        }
        guard figure.isAtTable, figure.settled > 0.5 else {
            if Pastime.isOn(figure, beat) {  // polishes its tool
                let rub = Float(sin(beat.time * 4)) * 0.05
                return Array(rest[0...1]) + [
                    Vec(wide + 0.1, high - 0.02, deep - 0.08), Vec(0.08 + rub, high + 0.1, deep - 0.2),
                ]
            }
            return rest
        }
        return atTable(figure, beat, raised, rest)
    }

    private func atTable(_ figure: Figure, _ beat: Beat, _ raised: Float, _ rest: [Vec]) -> [Vec] {
        let wide = shoulder.x, high = shoulder.y, deep = shoulder.z
        switch figure.doing.action {
        case .stuck:
            return [-1, 1].flatMap { sign in
                [Vec(sign * (wide + 0.13), high + 0.1, deep - 0.06), Vec(sign * wide * 0.75, high + 0.24, deep - 0.15)]
            }
        case .type, .read, .still, .talk, .listen, .learn, .think:
            let tap = figure.doing.action == .type && !beat.still ? Float(sin(beat.time * 13)) * 0.014 : 0
            return [Float(-1), 1].flatMap { sign in
                [
                    Vec(sign * (wide + 0.07), high - 0.14, deep - 0.14),
                    Vec(sign * 0.15, 0.80 - raised + max(0, sign * tap), -0.47),
                ]
            }
        default: return rest
        }
    }

    private static let faces: [Doing.Mark: Face] = [
        .waiting: .ask, .stuck: .stuck, .asleep: .asleep, .unknown: .unknown,
    ]

    private func expression(_ figure: Figure, _ beat: Beat) -> Face {
        if isOff { return .dark }
        if figure.gesture != nil { return .happy }
        if let mark = figure.doing.mark { return Self.faces[mark] ?? .unknown }
        if figure.isTravelling { return .focused }
        switch figure.doing.action {
        case .think:  // a slow blink
            return !beat.still && beat.time.truncatingRemainder(dividingBy: 3.2) < 0.4 ? .blink : .thinking
        case .rest: return .asleep
        case .sitBack: return .happy
        default: return .focused
        }
    }
}
