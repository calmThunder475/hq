import Foundation
import HQBuilding
import RealityKit

/// Flat things on the floor: the concrete, the lane, the walkways and the crossings.
@MainActor enum Meshes {
    /// A flat piece through four corners, counterclockwise from above. The concrete repeats every 8 m.
    static func quad(_ corners: [Point], _ height: Double) -> MeshDescriptor {
        var mesh = MeshDescriptor()
        mesh.positions = .init(corners.map { Vec($0, height) })
        mesh.normals = .init(Array(repeating: Vec(0, 1, 0), count: 4))
        mesh.textureCoordinates = .init(corners.map { SIMD2(Float($0.x / 8), Float($0.y / 8)) })
        mesh.primitives = .triangles([0, 1, 2, 0, 2, 3])
        return mesh
    }

    static func box(_ left: Double, _ near: Double, _ right: Double, _ far: Double, _ height: Double) -> MeshDescriptor
    {
        quad([Point(left, near), Point(right, near), Point(right, far), Point(left, far)], height)
    }

    /// A band of even width along a line, with mitred corners.
    static func ribbon(_ line: [Point], _ wide: Double, _ height: Double) -> MeshDescriptor {
        var points: [Point] = []
        for point in line where points.last.map({ $0.distance(to: point) > 1e-4 }) ?? true { points.append(point) }
        let loop = points.count > 2 && points[0].distance(to: points[points.count - 1]) < 1e-3
        func way(_ from: Int) -> Point {
            let part = points[from + 1] - points[from]
            return part * (1 / part.length)
        }
        var places: [Vec] = [], corners: [UInt32] = []
        for index in points.indices {
            let last = points.count - 1
            let into = index > 0 ? way(index - 1) : loop ? way(last - 1) : way(0)
            let onward = index < last ? way(index) : loop ? way(0) : way(last - 1)
            let middle = into + onward, along = middle * (1 / max(middle.length, 1e-6))
            let reach = min(wide / 2 / max(0.3, along.x * into.x + along.y * into.y), wide)
            let side = Point(-along.y, along.x) * reach
            places += [Vec(points[index] + side, height), Vec(points[index] - side, height)]
            if index > 0 {
                let now = UInt32(index * 2)
                corners += [now - 1, now + 1, now, now - 1, now, now - 2]
            }
        }
        var mesh = MeshDescriptor()
        mesh.positions = .init(places)
        mesh.normals = .init(Array(repeating: Vec(0, 1, 0), count: places.count))
        mesh.textureCoordinates = .init(places.map { SIMD2($0.x / 8, -$0.z / 8) })
        mesh.primitives = .triangles(corners)
        return mesh
    }

    static func entity(_ parts: [MeshDescriptor], _ material: any RealityKit.Material) -> Entity {
        guard !parts.isEmpty, let mesh = try? MeshResource.generate(from: parts) else { return Entity() }
        return ModelEntity(mesh: mesh, materials: [material])
    }

    /// The floor and everything painted on it, for a hall with so many extra rows.
    static func ground(rows: Int, _ pieces: Pieces) -> Entity {
        let holder = Entity(), front = FloorPlan.front(rows: rows)
        let edge = FloorPlan.edge, long = FloorPlan.long
        let floor = [
            box(FloorPlan.west - 0.3, front - 0.3, FloorPlan.east + 0.3, long + 0.3, 0),
            box(FloorPlan.east + 0.3, -0.3, Wing.east + 0.3, long + 0.3, 0),
        ]
        let shaded = [
            box(FloorPlan.west, FloorPlan.galleryStart, edge, long, 0.001),
            box(edge, FloorPlan.back, FloorPlan.east, long, 0.001),
        ]
        holder.addChild(entity(floor, pieces.material("concrete")))
        holder.addChild(entity(shaded, pieces.material("concrete_deep")))
        let lanes = FloorPlan.lanes(rows: rows)
        func band(_ lines: [[Point]], _ wide: Double, _ colour: String, _ height: Double) {
            holder.addChild(entity(lines.map { ribbon($0, wide, height) }, pieces.flat(colour)))
        }
        for (walks, wide) in [(FloorPlan.walks, FloorPlan.walk), (FloorPlan.paths, FloorPlan.path)] {
            band(walks, wide, "EDE9DD", 0.002)
            band(walks, wide - 0.12, "B9B6AE", 0.003)
        }
        band(lanes, FloorPlan.lane, "D08A0C", 0.004)
        band(lanes, FloorPlan.lane - 0.22, "47524F", 0.005)
        var plates: [MeshDescriptor] = [], stripes: [MeshDescriptor] = []
        for crossing in FloorPlan.crossings(rows: rows) {
            let spot = Spot(crossing.point, facing: crossing.way)
            func piece(_ along: Double, _ long: Double, _ wide: Double, _ height: Double) -> MeshDescriptor {
                let corners = [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)]
                    .map { spot.offset(along + $0.0 * long / 2, $0.1 * wide / 2).point }
                return quad(corners, height)
            }
            plates.append(piece(0, FloorPlan.lane + 0.7, crossing.wide, 0.006))
            for index in 0..<6 {
                stripes.append(piece((Double(index) - 2.5) * 0.31, 0.17, crossing.wide - 0.06, 0.007))
            }
        }
        holder.addChild(entity(plates, pieces.flat("5F6663", 0.5)))
        holder.addChild(entity(stripes, pieces.flat("EDE9DD", 0.6)))
        return holder
    }
}
