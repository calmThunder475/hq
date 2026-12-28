import Foundation
import HQBuilding
import RealityKit
import simd

/// The space between things: small cubes, each solid where a model has a surface. It is made from what is really drawn,
/// so the owner's camera can't be in a wall, a desk, a railing, a floor or the roof, whatever the models look like.
struct Air: Sendable {
    /// The side of a cube, in metres.
    static let side: Float = 0.2

    let low: Vec
    let wide: Int, high: Int, deep: Int
    private var solid: [UInt8]
    /// Cubes the camera can be in: open, with open ones all round, and in one piece with the rest.
    private(set) var open: [Bool] = []
    var count: Int { solid.count }
    var row: Int { wide }
    var layer: Int { wide * deep }

    /// A box of space. `surfaces` are triangles, three corners each.
    init(from low: Vec, to top: Vec, surfaces: [Vec], start: [Vec]) {
        let size = (top - low) / Self.side
        self.low = low
        (wide, high, deep) = (Int(size.x.rounded(.up)), Int(size.y.rounded(.up)), Int(size.z.rounded(.up)))
        solid = Array(repeating: 0, count: wide * high * deep)
        let edge = Vec(Float(wide), Float(high), Float(deep)), (wide, deep) = (wide, deep)
        solid.withUnsafeMutableBufferPointer { cubes in
            let grid = Grid(cubes: cubes, wide: wide, deep: deep, edge: edge)
            for index in stride(from: 0, to: surfaces.count - 2, by: 3) {
                grid.mark(
                    (surfaces[index] - low) / Self.side, (surfaces[index + 1] - low) / Self.side,
                    (surfaces[index + 2] - low) / Self.side)
            }
        }
        flood(from: start)
    }

    /// The cubes while they are being filled; places are measured in cubes.
    private struct Grid {
        let cubes: UnsafeMutableBufferPointer<UInt8>
        let wide: Int, deep: Int
        let edge: Vec

        func mark(_ spot: Vec) {
            guard all(spot .>= 0), all(spot .< edge) else { return }
            cubes[(Int(spot.y) * deep + Int(spot.z)) * wide + Int(spot.x)] = 1
        }

        /// Halves a triangle at its longest side until each part fits in a cube, and leaves out what lies outside. So a
        /// long thin rib is a row of pieces, not a whole field of them.
        func mark(_ one: Vec, _ two: Vec, _ three: Vec) {
            let least = simd_min(one, simd_min(two, three)), most = simd_max(one, simd_max(two, three))
            if any(most .< 0) || any(least .>= edge) { return }
            guard simd_reduce_max(most - least) > 0.75 else {
                mark(one)
                mark(two)
                mark(three)
                return mark((one + two + three) / 3)
            }
            let first = simd_distance_squared(one, two), second = simd_distance_squared(two, three)
            let third = simd_distance_squared(three, one)
            if first >= second, first >= third {
                halve(one, two, three)
            } else if second >= third {
                halve(two, three, one)
            } else {
                halve(three, one, two)
            }
        }

        private func halve(_ from: Vec, _ goal: Vec, _ top: Vec) {
            let half = (from + goal) * 0.5
            mark(from, half, top)
            mark(half, goal, top)
        }
    }

    private mutating func flood(from start: [Vec]) {
        var room = [Bool](repeating: false, count: solid.count), found = [Bool](repeating: false, count: solid.count)
        let row = wide, layer = wide * deep
        solid.withUnsafeBufferPointer { cubes in
            room.withUnsafeMutableBufferPointer { room in
                for rise in 1..<max(2, high - 1) {
                    for back in 1..<max(2, deep - 1) {
                        for side in 1..<max(2, wide - 1) {
                            let here = rise * layer + back * row + side
                            room[here] = Self.isClear(cubes, here, row, layer)
                        }
                    }
                }
            }
        }
        var next = start.compactMap(index).filter { room[$0] }
        next.forEach { found[$0] = true }
        room.withUnsafeBufferPointer { room in
            found.withUnsafeMutableBufferPointer { found in
                while let here = next.popLast() {
                    for step in [1, -1, row, -row, layer, -layer] where room[here + step] && !found[here + step] {
                        found[here + step] = true
                        next.append(here + step)
                    }
                }
            }
        }
        open = found
    }

    private static func isClear(_ cubes: UnsafeBufferPointer<UInt8>, _ here: Int, _ row: Int, _ layer: Int) -> Bool {
        if cubes[here] != 0 { return false }
        for rise in -1...1 {
            for back in -1...1 {
                let line = here + rise * layer + back * row
                if cubes[line - 1] | cubes[line] | cubes[line + 1] != 0 { return false }
            }
        }
        return true
    }

    func index(_ place: Vec) -> Int? {
        let spot = (place - low) / Self.side
        guard spot.x >= 0, spot.y >= 0, spot.z >= 0 else { return nil }
        let (side, rise, back) = (Int(spot.x), Int(spot.y), Int(spot.z))
        guard side < wide, rise < high, back < deep else { return nil }
        return (rise * deep + back) * wide + side
    }

    func middle(_ index: Int) -> Vec {
        let layer = wide * deep, inLayer = index % layer
        return low
            + (Vec(Float(inLayer % wide), Float(index / layer), Float(inLayer / wide)) + Vec(repeating: 0.5))
            * Self.side
    }

    /// Whether the camera may be here.
    func isOpen(_ place: Vec) -> Bool { index(place).map { open[$0] } ?? false }
    /// Whether there is something right here.
    func isSolid(_ place: Vec) -> Bool { index(place).map { solid[$0] != 0 } ?? false }
    /// Room for the camera and no more: through a door, or in a booth (owner change 16).
    func isSnug(_ place: Vec) -> Bool {
        guard holds(place), !isSolid(place) else { return false }
        let near: Float = 0.12
        return ![
            Vec(near, 0, 0), Vec(-near, 0, 0), Vec(0, near, 0), Vec(0, -near, 0), Vec(0, 0, near), Vec(0, 0, -near),
        ].contains { isSolid(place + $0) }
    }
    func holds(_ place: Vec) -> Bool { index(place) != nil }

    /// The nearest place in the box.
    func clamped(_ place: Vec) -> Vec {
        let size = Vec(Float(wide), Float(high), Float(deep)) * Self.side
        return simd_clamp(place, low + Vec(repeating: 0.3), low + size - Vec(repeating: 0.3))
    }

    /// Open all the way between two places.
    func isClear(_ from: Vec, _ goal: Vec) -> Bool {
        let pieces = max(1, Int((simd_distance(from, goal) / 0.04).rounded(.up)))
        return (0...pieces).allSatisfy { isOpen(blend(from, goal, Float($0) / Float(pieces))) }
    }

    /// The open place nearest to one that may be too close to something.
    func nearest(_ place: Vec, within reach: Int = 8) -> Vec? {
        if isOpen(place) { return place }
        var best: (place: Vec, far: Float)?
        for rise in -reach...reach {
            for back in -reach...reach {
                for side in -reach...reach {
                    let other = place + Vec(Float(side), Float(rise), Float(back)) * Self.side
                    let far = simd_distance(other, place)
                    if far < best?.far ?? .infinity, isOpen(other) { best = (other, far) }
                }
            }
        }
        return best?.place
    }

    /// The first solid place in a direction.
    func strike(_ from: Vec, _ way: Vec, far: Float = 90) -> Vec? {
        var gone: Float = 0.3
        while gone < far {
            let place = from + way * gone
            if isSolid(place) { return place }
            gone += Self.side / 2
        }
        return nil
    }
}

/// The open space on every floor: the hall with its mezzanine is one, each level above it another.
struct Airs: Sendable {
    let hall: Air
    let levels: [Deck: Air]

    func at(_ place: Vec) -> Air? { hall.holds(place) ? hall : levels.values.first { $0.holds(place) } }
    func on(_ deck: Deck) -> Air? { deck <= .gallery ? hall : levels[deck] }
}

extension Hall {
    /// Every triangle that stays where it is: the building, its rooms and furniture, not the doors, the lift or the crane.
    /// The milky film is only a look: it lies on glass that is solid anyway, and across the open door.
    /// It is read a few milliseconds at a time, so that no picture has to wait for it.
    func surfaces() async -> [Vec] {
        var out: [Vec] = [], left: [Entity] = [root], begin = ContinuousClock.now
        let moving = Set(([lift, crane, hour, minute] + (frost.map { [$0] } ?? [])).map(ObjectIdentifier.init))
        while let entity = left.popLast() {
            guard !moving.contains(ObjectIdentifier(entity)), !doors.parts.contains(ObjectIdentifier(entity)),
                !entity.name.contains("_shade")
            else { continue }
            if let mesh = entity.components[ModelComponent.self]?.mesh {
                let place = entity.transformMatrix(relativeTo: nil)
                for (places, corners) in shapes(of: mesh) {
                    let moved = places.map { (place * SIMD4($0, 1)).xyz }
                    out.append(contentsOf: corners.map { moved[$0] })
                }
            }
            left.append(contentsOf: entity.children)
            if ContinuousClock.now - begin > .milliseconds(4) {
                try? await Task.sleep(for: .milliseconds(2))
                begin = .now
            }
        }
        read = [:]
        return out
    }

    private func shapes(of mesh: MeshResource) -> [([Vec], [Int])] {
        if let known = read[ObjectIdentifier(mesh)] { return known.shapes }
        let shapes = mesh.contents.models.flatMap { model in
            model.parts.map { part in
                (part.positions.elements, part.triangleIndices?.elements.map(Int.init) ?? [])
            }
        }
        read[ObjectIdentifier(mesh)] = MeshShapes(mesh: mesh, shapes: shapes)
        return shapes
    }

    /// Where each floor's open space is looked for.
    nonisolated static func airs(_ surfaces: [Vec], front: Double, levels: [Deck], hasTerrace: Bool = false) -> Airs {
        func air(
            _ low: Double, _ top: Double, _ near: Double, _ start: Vec, _ east: Double = FloorPlan.east,
            far: Double = FloorPlan.long
        ) -> Air {
            Air(
                from: Vec(Float(FloorPlan.west), Float(low), Float(-far)),
                to: Vec(Float(east), Float(top), Float(-near)), surfaces: surfaces, start: [start])
        }
        // The terrace has the space over it to itself.
        let far = hasTerrace ? Wing.terrace.near - 0.6 : FloorPlan.long
        var above = Dictionary(
            uniqueKeysWithValues: levels.map {
                ($0, air($0.height - 0.2, $0.height + 5, 0, Vec(-1, Float($0.height) + 3.6, -20), far: far))
            })
        if hasTerrace {
            let box = Wing.terrace, floor = Deck.roof.height, middle = box.center
            above[.roof] = Air(
                from: Vec(Point(box.left - 0.6, box.far + 0.6), floor - 0.2),
                to: Vec(Point(box.right + 0.6, box.near - 0.6), floor + 4), surfaces: surfaces,
                start: [Vec(middle, floor + 3.4)])
        }
        return Airs(hall: air(-0.2, FloorPlan.peak - 0.4, front, Vec(-1, 5.6, -20), Wing.east), levels: above)
    }
}

extension SIMD4<Float> {
    fileprivate var xyz: Vec { Vec(x, y, z) }
}
