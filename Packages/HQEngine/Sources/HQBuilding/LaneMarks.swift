import Foundation

/// The robots' lanes as they are painted: two thin lines, dashed where people cross (owner change 22).
extension FloorPlan {
    /// How wide each painted line is, and how far apart their middles are.
    public static let paint = 0.08, track = 1.0

    /// A piece of one painted line, about a metre long, so that only the ones beside a moving robot light up.
    public struct LaneMark: Hashable, Sendable {
        public let line: [Point]
        public var middle: Point { line[line.count / 2] }
    }

    /// Both lines of every lane. Where two lanes meet, neither runs through the other, and what two lanes share is there once.
    public static func laneMarks(rows: Int = 0) -> [LaneMark] {
        let lanes = lanes(rows: rows), crossings = crossings(rows: rows)
        var out: [LaneMark] = []
        for (number, lane) in lanes.enumerated() {
            let middle = steps(lane, 0.25)
            for side in [-track / 2, track / 2] {
                var piece: [Point] = []
                func finish() {
                    if piece.count > 1 { out.append(LaneMark(line: piece)) }
                    piece = []
                }
                for (index, pair) in zip(middle, middle.dropFirst()).enumerated() {
                    let ends = [pair.0, pair.1].map { $0.point + $0.side * side }
                    let half = (ends[0] + ends[1]) * 0.5, centre = (pair.0.point + pair.1.point) * 0.5
                    let isShared = lanes.enumerated().contains { other, line in
                        guard other != number else { return false }
                        let far = distance(half, line)
                        return far < track / 2 - 0.05 || (other < number && far < track / 2 + 0.05)
                    }
                    let isGap =
                        index % 2 == 1 && crossings.contains { $0.point.distance(to: centre) < $0.wide / 2 + 0.2 }
                    guard !isShared, !isGap else { finish(); continue }
                    if piece.isEmpty { piece = [ends[0]] }
                    piece.append(ends[1])
                    if piece.count > 4 {
                        finish()
                        piece = []
                    }
                }
                finish()
            }
        }
        return out
    }

    /// How far a point is from a line.
    public static func distance(_ point: Point, _ line: [Point]) -> Double {
        zip(line, line.dropFirst()).map { Shape.distance(point, $0, $1) }.min() ?? .infinity
    }

    /// Whether a robot there is on a lane.
    public static func isOnLane(_ point: Point, rows: Int = 0) -> Bool {
        lanes(rows: rows).contains { distance(point, $0) < lane / 2 }
    }

    private static func steps(_ line: [Point], _ long: Double) -> [(point: Point, side: Point)] {
        var out: [(point: Point, side: Point)] = []
        let clean = line.reduce(into: [Point]()) { made, next in
            if made.last.map({ $0.distance(to: next) > 1e-4 }) ?? true { made.append(next) }
        }
        for (from, next) in zip(clean, clean.dropFirst()) {
            let way = next - from, far = way.length, count = max(1, Int((far / long).rounded()))
            let side = Point(-way.y / far, way.x / far)
            for index in 0..<count { out.append((from + way * (Double(index) / Double(count)), side)) }
            if next == clean.last { out.append((next, side)) }
        }
        return out
    }
}
