import HQBuilding
import HQScene
import SwiftUI

/// The floor the owner is on, small: where they are, which way they look, and a click goes there. The entrance is at the
/// bottom, as in the overview.
struct MiniMap: View {
    let model: AppModel
    static let size = CGSize(width: 206, height: 212)

    private var hall: HallModel { model.hall }

    var body: some View {
        // Every new picture moves the dot along.
        if hall.picture >= 0, let building = model.building, let here = hall.stage?.camera.position {
            let map = Map(
                front: building.front, back: FloorPlan.long, size: Self.size)
            VStack(alignment: .leading, spacing: 6) {
                Text(Building.title(of: here.deck).capitalizedFirst)
                    .font(Theme.label).foregroundStyle(Theme.textMuted)
                Canvas { context, _ in draw(context, map, building, here) }
                    .frame(width: Self.size.width, height: Self.size.height)
                    .contentShape(.rect)
                    .onTapGesture { hall.go(to: map.place($0), here.deck) }
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
            .help("Click a place to go there. M hides the map.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Map. You are here: \(hall.stage?.whereabouts ?? "")")
            .accessibilityIdentifier("office-map")
        }
    }

    private func draw(_ picture: GraphicsContext, _ map: Map, _ building: Building, _ here: Spot) {
        var context = picture
        let hall = map.path([
            Point(FloorPlan.west, building.front), Point(FloorPlan.east, building.front), Point(FloorPlan.east, 0),
            Point(Wing.east, 0), Point(Wing.east, FloorPlan.long), Point(FloorPlan.west, FloorPlan.long),
        ])
        guard here.deck != .roof else { return drawTerrace(context, map, here, on: hall) }
        context.fill(hall, with: .color(Theme.surface))
        context.stroke(hall, with: .color(Theme.textMuted), lineWidth: 1)
        context.clip(to: hall)
        if here.deck <= .gallery { drawWing(context, map, here.deck) }
        if here.deck == .gallery {
            let mezzanine = map.path([
                Point(FloorPlan.west, FloorPlan.galleryStart), Point(FloorPlan.edge, FloorPlan.galleryStart),
                Point(FloorPlan.edge, FloorPlan.back), Point(FloorPlan.east, FloorPlan.back),
                Point(FloorPlan.east, FloorPlan.long), Point(FloorPlan.west, FloorPlan.long),
            ])
            context.fill(mezzanine, with: .color(Theme.lamp.opacity(0.18)))
            context.stroke(mezzanine, with: .color(Theme.textMuted), lineWidth: 1)
        }
        let zones = FloorPlan.zones.map { ($0.id, $0.cell) } + building.extras.map { ($0.id, $0.cell) }
        for (id, cell) in zones where cell.deck == (here.deck > .gallery ? here.deck : .hall) {
            let floor = map.path(FloorPlan.rug(of: cell, isHub: id == "hub"))
            let accent = building.department(of: id).map { Color(cgColor: $0.accent) } ?? Theme.textMuted
            context.fill(floor, with: .color(accent.opacity(here.deck == .gallery ? 0.15 : 0.4)))
            context.stroke(floor, with: .color(accent), lineWidth: 1)
        }
        for place in FloorPlan.Place.allCases where place.upstairs == (here.deck == .gallery) && here.deck <= .gallery {
            context.stroke(map.path(place.outline), with: .color(Theme.ink.opacity(0.55)), lineWidth: 1)
        }
        mark(context, map, here)
    }

    /// The glass wall, the garage, the play zone and the gym, or the mezzanine above them.
    private func drawWing(_ context: GraphicsContext, _ map: Map, _ deck: Deck) {
        for zone in Wing.Zone.allCases where zone.floor == deck {
            let box = zone.box
            let shape = map.path([
                Point(box.left, box.near), Point(box.right, box.near), Point(box.right, box.far),
                Point(box.left, box.far),
            ])
            if deck == .gallery { context.fill(shape, with: .color(Theme.lamp.opacity(0.18))) }
            context.stroke(shape, with: .color(Theme.ink.opacity(0.55)), lineWidth: 1)
        }
    }

    /// On the roof there is only the terrace, in its place over the building.
    private func drawTerrace(_ context: GraphicsContext, _ map: Map, _ here: Spot, on roof: Path) {
        context.stroke(roof, with: .color(Theme.textMuted.opacity(0.5)), lineWidth: 1)
        let box = Wing.terrace
        let shape = map.path([
            Point(box.left, box.near), Point(box.right, box.near), Point(box.right, box.far), Point(box.left, box.far),
        ])
        context.fill(shape, with: .color(Theme.surface))
        context.stroke(shape, with: .color(Theme.textMuted), lineWidth: 1)
        mark(context, map, here)
    }

    /// The owner, and which way they look.
    private func mark(_ context: GraphicsContext, _ map: Map, _ here: Spot) {
        let dot = map.point(here.point)
        var look = Path()
        look.move(to: dot)
        for turn in [-28.0, 28] { look.addLine(to: map.point(here.point + Point(0, 7).turned(here.facing + turn))) }
        look.closeSubpath()
        context.fill(look, with: .color(Theme.accent.opacity(0.35)))
        let mark = Path(ellipseIn: CGRect(x: dot.x - 5, y: dot.y - 5, width: 10, height: 10))
        context.fill(mark, with: .color(Theme.accent))
        context.stroke(mark, with: .color(.white), lineWidth: 1.5)
    }

    /// Between the floor plan's metres and the map's points.
    struct Map {
        let front: Double
        /// The far end of what it shows.
        let back: Double
        let size: CGSize

        private var scale: Double {
            min(size.width / (Wing.east - FloorPlan.west), size.height / (back - front))
        }
        private var left: Double { (size.width - (Wing.east - FloorPlan.west) * scale) / 2 }

        func point(_ place: Point) -> CGPoint {
            CGPoint(x: left + (place.x - FloorPlan.west) * scale, y: size.height - (place.y - front) * scale)
        }
        func place(_ point: CGPoint) -> Point {
            Point(FloorPlan.west + (point.x - left) / scale, front + (size.height - point.y) / scale)
        }
        func path(_ corners: [Point]) -> Path {
            Path { path in
                path.addLines(corners.map(point))
                path.closeSubpath()
            }
        }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
