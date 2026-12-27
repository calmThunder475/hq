import Foundation

extension Ways {
    /// The steps that led here, first to last.
    static func back(from end: Int, _ before: (Int) -> Int?) -> [Int] {
        var path = [end], here = end
        while let previous = before(here) {
            path.append(previous)
            here = previous
        }
        return path.reversed()
    }

    struct Grid: Sendable {
        let origin: Point
        let columns: Int, rows: Int
        var free: [Bool]

        init(_ left: Double, _ near: Double, _ right: Double, _ distant: Double, free test: (Point) -> Bool) {
            origin = Point(left, near)
            columns = Int(((right - left) / Ways.tile).rounded(.up))
            rows = Int(((distant - near) / Ways.tile).rounded(.up))
            free = []
            free.reserveCapacity(columns * rows)
            for row in 0..<rows {
                for column in 0..<columns {
                    free.append(
                        test(Point(left + (Double(column) + 0.5) * Ways.tile, near + (Double(row) + 0.5) * Ways.tile)))
                }
            }
        }
        func point(_ position: Int) -> Point {
            Point(
                origin.x + (Double(position % columns) + 0.5) * Ways.tile,
                origin.y + (Double(position / columns) + 0.5) * Ways.tile)
        }
        func index(_ spot: Point) -> Int? {
            let third = Int(((spot.x - origin.x) / Ways.tile).rounded(.down)),
                across = Int(((spot.y - origin.y) / Ways.tile).rounded(.down))
            return third >= 0 && across >= 0 && third < columns && across < rows ? across * columns + third : nil
        }
        /// The free tile nearest to a point, within arm's reach of a chair or sofa.
        func nearest(_ spot: Point) -> Int? {
            if let position = index(spot), free[position] { return position }
            let reach = 6
            let third = Int(((spot.x - origin.x) / Ways.tile).rounded(.down)),
                across = Int(((spot.y - origin.y) / Ways.tile).rounded(.down))
            guard third >= -reach, across >= -reach, third < columns + reach, across < rows + reach else { return nil }
            var best: (Int, Double)?
            for row in max(0, across - reach)...min(rows - 1, max(0, across + reach)) {
                for column in max(0, third - reach)...min(columns - 1, max(0, third + reach)) {
                    let position = row * columns + column
                    guard free[position] else { continue }
                    let far = point(position).distance(to: spot)
                    if far < best?.1 ?? .infinity { best = (position, far) }
                }
            }
            return best?.0
        }
        /// Free all along a straight line.
        func clear(_ begin: Point, _ finish: Point) -> Bool {
            let pieces = max(1, Int(begin.distance(to: finish) / 0.1))
            return (0...pieces).allSatisfy {
                index(begin.toward(finish, Double($0) / Double(pieces))).map { free[$0] } ?? false
            }
        }

        /// The shortest way from a tile to the first tile that `done` accepts. `goal` only makes it faster.
        func search(from start: Int, goal: Point?, done: (Int) -> Bool) -> [Point]? {
            var cost = [Double](repeating: .infinity, count: free.count),
                from = [Int32](repeating: -1, count: free.count)
            var heap = Heap()
            cost[start] = 0
            heap.push(0, start)
            while let (_, here) = heap.pop() {
                if done(here) {
                    return Ways.back(from: here) { from[$0] < 0 ? nil : Int(from[$0]) }.map(point)
                }
                let third = here % columns, across = here / columns
                for (stepX, stepY) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                    let nextX = third + stepX, nextY = across + stepY
                    guard nextX >= 0, nextY >= 0, nextX < columns, nextY < rows, free[nextY * columns + nextX] else {
                        continue
                    }
                    if stepX != 0, stepY != 0, !free[across * columns + nextX] || !free[nextY * columns + third] {
                        continue
                    }
                    let next = nextY * columns + nextX, total = cost[here] + (stepX != 0 && stepY != 0 ? 1.41421356 : 1)
                    if total < cost[next] {
                        cost[next] = total
                        from[next] = Int32(here)
                        heap.push(total + (goal.map { point(next).distance(to: $0) / Ways.tile } ?? 0), next)
                    }
                }
            }
            return nil
        }
        /// A path without the grid's little corners.
        func pulled(_ path: [Point]) -> [Point] {
            guard path.count > 2 else { return path }
            var out = [path[0]], position = 0
            while position < path.count - 1 {
                var other = min(path.count - 1, position + 60)
                while other > position + 1, !clear(path[position], path[other]) { other -= 1 }
                out.append(path[other])
                position = other
            }
            return out
        }
    }

    struct Heap {
        private var items: [(Double, Int)] = []
        mutating func push(_ key: Double, _ value: Int) {
            items.append((key, value))
            var position = items.count - 1
            while position > 0, items[position].0 < items[(position - 1) / 2].0 {
                items.swapAt(position, (position - 1) / 2)
                position = (position - 1) / 2
            }
        }
        mutating func pop() -> (Double, Int)? {
            guard let top = items.first else { return nil }
            let last = items.removeLast()
            guard !items.isEmpty else { return top }
            items[0] = last
            var position = 0
            while true {
                var least = position
                for child in [2 * position + 1, 2 * position + 2]
                where child < items.count && items[child].0 < items[least].0 {
                    least = child
                }
                if least == position { return top }
                items.swapAt(position, least)
                position = least
            }
        }
    }
}
