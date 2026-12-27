import Foundation
import simd

/// How a person holds themselves: the places of their joints, in metres, feet at 0 and facing -z.
struct Pose {
    var hip: Vec
    var chest: Vec
    var head: Vec
    /// Up or down, in degrees.
    var look: Float
    /// Left and right: elbow and hand, knee and ankle.
    var arms: [[Vec]]
    var legs: [[Vec]]

    var sits: Bool { hip.y < 0.75 }

    private struct Stored: Decodable {
        let hip: [Float], chest: [Float], head: [Float], look: Float, arms: [[[Float]]], legs: [[[Float]]]
    }

    /// The poses the pictures were made with, and the few that are only a change of one of them.
    static func read(_ file: URL) -> [String: Pose] {
        let data = (try? Data(contentsOf: file)) ?? Data()
        let stored = (try? JSONDecoder().decode([String: Stored].self, from: data)) ?? [:]
        func point(_ list: [Float]) -> Vec { list.count == 3 ? Vec(list[0], list[2], -list[1]) : .zero }
        var poses = stored.mapValues { one in
            Pose(
                hip: point(one.hip), chest: point(one.chest), head: point(one.head), look: one.look,
                arms: one.arms.map { $0.map(point) }, legs: one.legs.map { $0.map(point) })
        }
        guard let stand = poses["stand"], let sit = poses["listen"], let hold = poses["tablet"] else { return poses }
        poses["sleep"] = sit.changed {  // the head on the arms, on the desk
            $0.chest = Vec(0, 0.86, -0.15)
            $0.head = Vec(0, 0.94, -0.36)
            $0.look = -62
            $0.arms = [
                [Vec(-0.31, 0.79, -0.24), Vec(0.05, 0.79, -0.42)], [Vec(0.31, 0.79, -0.24), Vec(-0.05, 0.8, -0.46)],
            ]
        }
        poses["back"] = sit.changed {  // sits back, hands in the lap
            $0.chest = Vec(0, 0.92, 0.05)
            $0.head = Vec(0, 1.25, 0.05)
            $0.arms = [
                [Vec(-0.24, 0.7, 0.0), Vec(-0.07, 0.64, -0.2)], [Vec(0.24, 0.7, 0.0), Vec(0.07, 0.64, -0.2)],
            ]
        }
        poses["celebrate"] = stand.changed {
            $0.look = 8
            $0.arms = [
                [Vec(-0.27, 1.42, -0.1), Vec(-0.2, 1.72, -0.18)], [Vec(0.29, 1.47, -0.14), Vec(0.2, 1.72, -0.34)],
            ]
        }
        poses["wave"] = stand.changed { $0.arms[1] = [Vec(0.32, 1.33, -0.04), Vec(0.4, 1.62, -0.12)] }
        poses["stretch"] = stand.changed {
            $0.look = 14
            $0.arms = [[Vec(-0.25, 1.56, 0.02), Vec(-0.1, 1.82, 0.0)], [Vec(0.25, 1.56, 0.02), Vec(0.1, 1.82, 0.0)]]
        }
        poses["hold"] = hold.changed { $0.look = 0 }
        return poses
    }

    func changed(_ change: (inout Pose) -> Void) -> Pose {
        var pose = self
        change(&pose)
        return pose
    }

    var mirrored: Pose {
        func flip(_ point: Vec) -> Vec { Vec(-point.x, point.y, point.z) }
        return changed {
            $0.arms = arms.reversed().map { $0.map(flip) }
            $0.legs = legs.reversed().map { $0.map(flip) }
        }
    }

    func toward(_ goal: Pose, _ share: Float) -> Pose {
        func limbs(_ from: [[Vec]], _ next: [[Vec]]) -> [[Vec]] {
            zip(from, next).map { zip($0, $1).map { blend($0, $1, share) } }
        }
        return Pose(
            hip: blend(hip, goal.hip, share), chest: blend(chest, goal.chest, share),
            head: blend(head, goal.head, share), look: look + (goal.look - look) * share,
            arms: limbs(arms, goal.arms), legs: limbs(legs, goal.legs))
    }

    struct Joint {
        var place: Vec
        var turn: simd_quatf
    }

    /// The place and turn of every joint of the skeleton, compared with how it was built (`rest`).
    func joints(_ rest: Pose) -> [String: Joint] {
        let lean = simd_quatf(from: Vec(0, 1, 0), to: normalize(chest - hip))
        var out = [
            "hip": Joint(place: hip, turn: lean), "chest": Joint(place: chest, turn: lean),
            "head": Joint(place: head, turn: simd_quatf(angle: look * .pi / 180, axis: Vec(1, 0, 0))),
        ]
        func way(_ from: Vec, _ next: Vec) -> Vec { normalize(next - from) }
        for (index, side) in ["left", "right"].enumerated() {
            let sign: Float = index == 0 ? -1 : 1, arm = arms[index], leg = legs[index]
            let restArm = rest.arms[index], restLeg = rest.legs[index]
            let shoulder = chest + lean.act(Vec(sign * 0.172, 0.11, 0))
            let restShoulder = rest.chest + Vec(sign * 0.172, 0.11, 0)
            let upper = simd_quatf(from: way(restShoulder, restArm[0]), to: way(shoulder, arm[0]))
            let fore = simd_quatf(from: way(restArm[0], restArm[1]), to: way(arm[0], arm[1]))
            out[side + "_upper"] = Joint(place: shoulder, turn: upper)
            out[side + "_fore"] = Joint(place: arm[0], turn: fore)
            out[side + "_hand"] = Joint(place: arm[1], turn: fore)
            let root = hip + Vec(sign * 0.082, -0.04, 0), restRoot = rest.hip + Vec(sign * 0.082, -0.04, 0)
            let thigh = simd_quatf(from: way(restRoot, restLeg[0]), to: way(root, leg[0]))
            let shin = simd_quatf(from: way(restLeg[0], restLeg[1]), to: way(leg[0], leg[1]))
            out[side + "_thigh"] = Joint(place: root, turn: thigh)
            out[side + "_shin"] = Joint(place: leg[0], turn: shin)
            out[side + "_foot"] = Joint(place: leg[1], turn: .still)
        }
        return out
    }
}
