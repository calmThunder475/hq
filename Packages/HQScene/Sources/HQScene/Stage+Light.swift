import Foundation
import HQBuilding
import RealityKit

extension Stage {
    // MARK: Light

    func setLight(_ now: Date, _ calendar: Calendar) {
        let next = Daylight(now, calendar)
        if abs(next.hour - daylight.hour) > 0.004 || !isOpen { stir(for: 0.1) }
        daylight = next
        light.set(next, front: crowd.building.front)
        hall.setClock(next.hour, isLit: next.day < 0.5)
        light.set(lamps(), day: next.day)
        for (id, desk) in hall.desks {
            desk.lamp.isEnabled = next.day < 0.5 && (doing[id]?.place == .desk && crowd.figures[id]?.isThere == true)
        }
    }

    /// Lamps where people are: over the zones with someone at work first, then the shared places.
    private func lamps() -> [Light.Lamp] {
        var zones: [String: Int] = [:], places: [Vec] = []
        for (id, now) in doing {
            switch now.place {
            case .desk, .visiting: if let zone = crowd.building.desk(of: id)?.zone { zones[zone, default: 0] += 1 }
            case .home: break
            default:
                let spot = crowd.figures[id]?.target ?? FloorPlan.inside
                let above = Vec(spot.point, spot.deck.height + (spot.deck == .hall ? 4.0 : 2.4))
                if places.allSatisfy({ simd_distance($0, above) > 5 }) { places.append(above) }
            }
        }
        // A lamp over every group of desks, brighter where someone works (owner change 22).
        let over = hall.pendants.keys.sorted { (zones[$0] ?? 0, $1) > (zones[$1] ?? 0, $0) }.compactMap { zone in
            crowd.building.cell(of: zone).flatMap { cell -> Light.Lamp? in
                guard isDrawn(cell.deck) else { return nil }
                return Light.Lamp(
                    place: Vec(cell.center, cell.deck.height + 4.7), power: zones[zone] == nil ? 260_000 : 420_000,
                    reach: 13, wide: 104)
            }
        }
        let shared = places.sorted { ($0.x, $0.z) < ($1.x, $1.z) }.map {
            Light.Lamp(place: $0, power: 45_000, reach: 9, wide: 120)
        }
        return Array((Light.house + over + shared).prefix(Light.lampCount))
    }
}
