import Foundation
import HQBuilding
import simd

/// Finds ways through the open space, away from the main thread, so that no picture waits for one. It keeps its buffers:
/// the hall has nearly four million cubes.
actor Wayfinder {
    private var buffers = Air.Buffers()

    /// Round everyone who stands there now; nil when there is no way.
    func way(in air: Air, from begin: Vec, to finish: Vec, round others: [Vec]) -> [Vec]? {
        guard !Task.isCancelled else { return nil }
        let taken = others.reduce(into: Set()) { $0.formUnion(air.body(at: $1)) }
        return air.way(from: begin, to: finish, round: taken, &buffers)
    }
}

extension Air {
    /// What a search writes down. A cube's numbers count only if its stamp is this search's, so nothing is ever cleared.
    struct Buffers: Sendable {
        fileprivate var cost: [Float] = []
        fileprivate var before: [Int32] = []
        fileprivate var stamp: [UInt32] = []
        fileprivate var round: UInt32 = 0
        fileprivate var heap = Heap()

        fileprivate mutating func begin(_ count: Int) {
            if stamp.count < count || round == .max {
                cost = Array(repeating: 0, count: count)
                before = Array(repeating: -1, count: count)
                stamp = Array(repeating: 0, count: count)
                round = 0
            }
            round += 1
            heap.clear()
        }
    }

    /// Cubes someone's body takes rise, so that a way goes round them.
    func body(at place: Vec) -> Set<Int> {
        var out: Set<Int> = []
        let reach = Int((Camera.apart / Self.side).rounded(.up))
        for rise in 0...10 {
            for back in -reach...reach {
                for side in -reach...reach {
                    let way = Vec(Float(side), 0, Float(back)) * Self.side
                    guard simd_length(way) <= Camera.apart + 0.1 else { continue }
                    if let cube = index(place + way + Vec(0, Float(rise) * Self.side, 0)) { out.insert(cube) }
                }
            }
        }
        return out
    }

    /// The nearest open place that a straight line reaches without touching anything: out of a doorway or a tight corner.
    private func wayOut(_ place: Vec, within reach: Int = 8) -> Vec? {
        if isOpen(place) { return place }
        var near: [(place: Vec, far: Float)] = []
        for rise in -reach...reach {
            for back in -reach...reach {
                for side in -reach...reach {
                    let other = place + Vec(Float(side), Float(rise), Float(back)) * Self.side
                    if isOpen(other) { near.append((other, simd_distance(other, place))) }
                }
            }
        }
        near.sort { $0.far < $1.far }
        let reached = near.first { other in
            let pieces = max(1, Int((other.far / 0.05).rounded(.up)))
            return (1...pieces).allSatisfy { isSnug(blend(place, other.place, Float($0) / Float(pieces))) }
        }
        return (reached ?? near.first)?.place
    }

    /// The way from one place to another through open space, without corners; nil when there is none.
    func way(from begin: Vec, to finish: Vec, round taken: Set<Int> = [], _ buffers: inout Buffers) -> [Vec]? {
        guard let first = wayOut(begin).flatMap(index), let last = wayOut(finish).flatMap(index) else { return nil }
        guard let cubes = search(first, last, taken, &buffers) else { return nil }
        let clear = { (from: Vec, goal: Vec) in isClear(from, goal, round: taken) }
        var points = [cubes[0]], position = 0
        while position < cubes.count - 1 {
            var other = min(cubes.count - 1, position + 160)
            while other > position + 1, !clear(cubes[position], cubes[other]) {
                other -= max(1, (other - position) / 8)
            }
            points.append(cubes[other])
            position = other
        }
        for _ in 0..<3 { points = Self.softened(points, clear) }
        return [begin] + points + [finish]
    }

    private func isClear(_ from: Vec, _ goal: Vec, round taken: Set<Int>) -> Bool {
        let pieces = max(1, Int((simd_distance(from, goal) / 0.04).rounded(.up)))
        return (0...pieces).allSatisfy {
            guard let cube = index(blend(from, goal, Float($0) / Float(pieces))) else { return false }
            return open[cube] && !taken.contains(cube)
        }
    }

    /// Every corner becomes two softer ones where there is room.
    private static func softened(_ points: [Vec], _ isClear: (Vec, Vec) -> Bool) -> [Vec] {
        guard points.count > 2 else { return points }
        var out = [points[0]]
        for index in 1..<(points.count - 1) {
            let into = blend(points[index], points[index - 1], 0.25),
                from = blend(points[index], points[index + 1], 0.25)
            if isClear(into, from) { out += [into, from] } else { out.append(points[index]) }
        }
        return out + [points[points.count - 1]]
    }

    private func search(_ first: Int, _ last: Int, _ taken: Set<Int>, _ buffers: inout Buffers) -> [Vec]? {
        if first == last { return [middle(first)] }
        let goal = middle(last), row = row, layer = layer
        buffers.begin(count)
        let round = buffers.round
        func note(_ cube: Int, _ cost: Float, _ before: Int32) {
            buffers.cost[cube] = cost
            buffers.before[cube] = before
            buffers.stamp[cube] = round
        }
        note(first, 0, -1)
        buffers.heap.push(0, first)
        while let here = buffers.heap.pop() {
            if here == last {
                var path = [middle(last)], now = here
                while buffers.before[now] >= 0 {
                    now = Int(buffers.before[now])
                    path.append(middle(now))
                }
                return path.reversed()
            }
            let total = buffers.cost[here] + Self.side
            for step in [1, -1, row, -row, layer, -layer] {
                let next = here + step
                guard open[next], buffers.stamp[next] != round || total < buffers.cost[next],
                    !taken.contains(next) || next == last
                else { continue }
                note(next, total, Int32(here))
                // A little greedy: a good way soon beats the shortest one late.
                buffers.heap.push(total + simd_distance(middle(next), goal) * 1.6, next)
            }
        }
        return nil
    }

    fileprivate struct Heap: Sendable {
        private var items: [(key: Float, value: Int)] = []
        mutating func clear() { items.removeAll(keepingCapacity: true) }
        mutating func push(_ key: Float, _ value: Int) {
            items.append((key, value))
            var position = items.count - 1
            while position > 0, items[position].key < items[(position - 1) / 2].key {
                items.swapAt(position, (position - 1) / 2)
                position = (position - 1) / 2
            }
        }
        mutating func pop() -> Int? {
            guard let top = items.first else { return nil }
            let last = items.removeLast()
            guard !items.isEmpty else { return top.value }
            items[0] = last
            var position = 0
            while true {
                var least = position
                for child in [2 * position + 1, 2 * position + 2]
                where child < items.count && items[child].key < items[least].key { least = child }
                if least == position { return top.value }
                items.swapAt(position, least)
                position = least
            }
        }
    }
}
