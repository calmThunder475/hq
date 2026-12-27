import Foundation
import HQBuilding
import RealityKit

/// A person: one skinned body, a head with their own hair, and what they hold.
@MainActor final class Human: Placed, Body {
    static let skins = ["E7B998", "C98F6B", "8E5B3F", "5C3A29", "DDA883"]
    static let hairs = ["2B211C", "4A3022", "7A5232", "17161A", "B08A5B", "8B8884"]
    static let trousers = ["2F3A4C", "33343A", "8C7B62", "4B5E78", "55534F"]
    static let shoes = ["E9E6DF", "26262A", "6B4A34"]
    static let tops: [Department: String] = [
        .leadership: "3B465C", .product: "6F8A69", .design: "7D6A90", .engineering: "557690", .data: "57857F",
        .business: "84835A", .marketing: "A06A7E", .people: "8CA1B2",
    ]

    let top: Float = 1.95
    var face: Vec { head.visualBounds(relativeTo: root).center }
    private let poses: [String: Pose]
    private var body: ModelEntity?
    private let head: Entity
    private let folder: Entity
    private let parcel: Entity
    private let mug: Entity
    private var held: Pose?
    private var names: [[String]] = []
    private var isDirty = true

    init(_ worker: Worker, _ pieces: Pieces, as given: Person? = nil) {
        let known = Roster[worker.role], number = Roster.all.firstIndex { $0.role == worker.role } ?? 0
        let person = given ?? known?.person ?? Roster.all[0].person
        poses = pieces.poses
        head = pieces.copy("head_" + person.cut.rawValue)
        folder = pieces.copy("folder")
        parcel = pieces.copy("parcel")
        mug = pieces.copy("mug")
        super.init()
        let figure = pieces.copy("figure_" + person.outfit.rawValue)
        let colours = [
            "skin": Self.skins[person.skin % Self.skins.count], "hair": Self.hairs[person.hair % Self.hairs.count],
            "top": Self.tops[worker.department] ?? "5B6B7F", "leg": Self.trousers[number % Self.trousers.count],
            "shoe": Self.shoes[number % 3], "sole": "E9E6DF", "tee": "E9E4D8", "collar": "EFEBE1", "ink": "2A2422",
            "lips": "9A5A4C",
        ]
        for entity in [figure, head] {
            entity.tint { name in
                colours[name].map { pieces.flat($0, name == "skin" ? 0.55 : name == "hair" ? 0.62 : 0.9) }
            }
        }
        root.addChild(figure)
        figure.each { entity in
            if let model = entity as? ModelEntity, !model.jointNames.isEmpty { body = model }
        }
        names = body?.jointNames.map { $0.split(separator: "/").map(String.init) } ?? []
        for entity in [head, folder, parcel, mug] { root.addChild(entity) }
    }

    func show(_ figure: Figure, _ beat: Beat) {
        place(figure, beat, lift: (figure.rest?.height ?? 0) * figure.seated)
        let wanted = wanted(figure, beat)
        let pose = beat.still ? wanted : held.map { $0.toward(wanted, easing(figure.isMoving ? 14 : 7, beat.passed)) }
        set(pose ?? wanted)
        let (turn, nod) = glance(figure, beat)
        if turn != 0 || nod != 0 {
            head.orientation =
                simd_quatf(angle: turn, axis: Vec(0, 1, 0)) * simd_quatf(angle: nod, axis: Vec(1, 0, 0))
                * head.orientation
        }
        carry(figure, pose ?? wanted)
    }

    private func named(_ name: String) -> Pose { poses[name] ?? poses["stand"] ?? Self.blank }
    private static let blank = Pose(
        hip: Vec(0, 0.95, 0), chest: Vec(0, 1.3, 0), head: Vec(0, 1.62, 0), look: 0,
        arms: Array(repeating: [Vec(0, 1.1, 0), Vec(0, 0.9, 0)], count: 2),
        legs: Array(repeating: [Vec(0, 0.5, 0), Vec(0, 0.09, 0)], count: 2))

    private func wanted(_ figure: Figure, _ beat: Beat) -> Pose {
        if figure.isMoving { return step(figure) }
        if let gesture = figure.gesture {
            switch gesture {
            case .handOver: return named("hold")
            case .celebrate: return named("celebrate")
            case .greet:
                let sway = beat.still ? 0 : Float(sin(beat.time * 7)) * 0.05
                return named("wave").changed { $0.arms[1][1].x += sway }
            case .lookAround: return named("stand")
            }
        }
        let stands = figure.load == nil ? named("stand") : named("hold")
        if beat.raise > 0, figure.doing.place == .desk, figure.errands.isEmpty, !figure.isTravelling {
            return stands.toward(atHighDesk(figure, beat), Float(figure.seated))
        }
        guard figure.hasSeat else { return figure.isTravelling ? stands : standing(figure, beat) }
        return stands.toward(sitting(figure, beat), Float(figure.seated))
    }

    /// Two steps make a cycle of 1.5 m.
    private func step(_ figure: Figure) -> Pose {
        let walk = named("walk"), swing = Float(sin(figure.travelled / 1.5 * 2 * .pi))
        var pose = walk.mirrored.toward(walk, 0.5 + 0.5 * swing)
        pose.hip.y -= 0.02 * abs(swing)
        if figure.load != nil { pose.arms = named("hold").arms }
        return pose
    }

    private func standing(_ figure: Figure, _ beat: Beat) -> Pose {
        switch figure.doing.place {
        case .outbox: return figure.load == nil ? named("stand") : named("hold")
        case .visiting: return named("tablet").changed { $0.arms = named("talk").arms }
        case .rest:
            if let pose = figure.rest?.pose, pose != "mug" { return playing(pose, figure, beat) }
            return Pastime.isOn(figure, beat)
                ? named("mug")
                : named("mug").changed {
                    $0.arms[1] = [Vec(0.24, 1.13, -0.02), Vec(0.13, 1.06, -0.26)]
                }
        default: return named("stand")
        }
    }

    /// At a standing desk everything happens on their feet, with the hands on the higher top.
    private func atHighDesk(_ figure: Figure, _ beat: Beat) -> Pose {
        var pose = named("stand_type")
        let lift = Vec(0, Float(FloorPlan.raise), 0)
        switch figure.doing.action {
        case .type:
            guard !beat.still else { return pose }
            let tap = Float(sin(beat.time * 13)) * 0.012
            pose.arms[0][1].y += max(0, tap)
            pose.arms[1][1].y += max(0, -tap)
        case .stuck, .think:
            pose.arms = named(figure.doing.action == .stuck ? "stuck" : "lean").arms.map { $0.map { $0 + lift } }
        default: break
        }
        return pose
    }

    /// On a machine or at a game. It moves only while it is their turn for a little break, so that a quiet office rests.
    private func playing(_ name: String, _ figure: Figure, _ beat: Beat) -> Pose {
        let pose = named(name)
        guard Pastime.isOn(figure, beat) else { return pose }
        let swing = Float(sin(beat.time * (name == "run" ? 9 : 4))) * 0.5 + 0.5
        switch name {
        case "run", "climb": return pose.mirrored.toward(pose, swing)
        case "row", "punch", "putt", "shoot", "cue":
            return pose.changed { for side in 0...1 { $0.arms[side][1].z += (swing - 0.5) * 0.22 } }
        default: return pose
        }
    }

    private var stretching: Pose {
        named("sofa").changed {
            $0.arms = [[Vec(-0.27, 1.3, 0.1), Vec(-0.1, 1.5, 0.06)], [Vec(0.27, 1.3, 0.1), Vec(0.1, 1.5, 0.06)]]
        }
    }

    /// Fingers on the keys: one hand, then the other.
    private func typing(_ beat: Beat) -> Pose {
        guard !beat.still else { return named("type") }
        let tap = Float(sin(beat.time * 13)) * 0.012
        return named("type").changed {
            $0.arms[0][1].y += max(0, tap)
            $0.arms[1][1].y += max(0, -tap)
        }
    }

    private func sitting(_ figure: Figure, _ beat: Beat) -> Pose {
        switch figure.doing.action {
        case .type: return typing(beat)
        case .read: return named("listen").changed { $0.look = -8 }
        case .think: return named("lean")
        case .stuck: return named("stuck")
        case .sleep: return named("sleep")
        case .sitBack: return named("back")
        case .talk:
            let beatHand = beat.still ? 0 : Float(sin(beat.time * 2.2)) * 0.05
            return named("listen").changed { $0.arms[1] = [Vec(0.25, 0.84, -0.1), Vec(0.2, 0.98 + beatHand, -0.34)] }
        case .rest:
            if let pose = figure.rest?.pose { return playing(pose, figure, beat) }
            return Pastime.isOn(figure, beat) ? stretching : named("sofa")
        default: return named("listen")
        }
    }

    private func carry(_ figure: Figure, _ pose: Pose) {
        let hands = (pose.arms[0][1] + pose.arms[1][1]) * 0.5
        folder.isEnabled = figure.load == .work
        folder.position = hands + Vec(0, -0.06, -0.04)
        if case .parcel = figure.load { parcel.isEnabled = true } else { parcel.isEnabled = false }
        parcel.position = hands + Vec(0, -0.1, -0.12)
        parcel.scale = Vec(repeating: 0.72)
        var coffee = false
        if case .rest = figure.doing.place, !figure.hasSeat {
            coffee = figure.isThere && [nil, "mug"].contains(figure.rest?.pose)
        }
        mug.isEnabled = coffee
        mug.position = pose.arms[1][1] + Vec(-0.02, 0, -0.04)
    }

    private func set(_ pose: Pose) {
        held = pose
        guard let body, let rest = poses["rest"] else { return }
        let joints = pose.joints(rest)
        // The skeleton keeps Blender's upright.
        let fix = simd_quatf(angle: .pi / 2, axis: Vec(1, 0, 0))
        var transforms = body.jointTransforms
        for (index, path) in names.enumerated() {
            guard let name = path.last, let own = joints[name] else { continue }
            var turn = own.turn, place = own.place
            if path.count > 1, let parent = joints[path[path.count - 2]] {
                turn = parent.turn.inverse * own.turn
                place = parent.turn.inverse.act(own.place - parent.place)
            }
            transforms[index] = Transform(rotation: fix * turn * fix.inverse, translation: fix.act(place))
        }
        body.jointTransforms = transforms
        head.position = pose.head
        head.orientation = simd_quatf(angle: pose.look * .pi / 180, axis: Vec(1, 0, 0))
    }
}
