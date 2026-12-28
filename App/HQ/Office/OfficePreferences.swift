import Foundation
import HQBuilding

/// Settings → Office: the owner's hours, and what the office may do beyond showing the work. Kept in the preferences.
struct OfficePreferences: Codable, Equatable {
    /// Minutes after midnight.
    var evening = 19 * 60
    var morning = 8 * 60
    var sound = true
    var celebration = true
    var opensOnBalcony = true
    var ownerFigure = false
    /// Slower walking, flying and turning.
    var comfort = false
    /// 1 is 2.5 metres a second on foot and 8 in the air.
    var pace = 1.0
    /// Dragging right looks left, and down looks up.
    var invertsLook = false
    /// A click in Walk or Fly captures the pointer to look round.
    var looksByMouse = true
    /// The controls for flying and walking have been shown.
    var knowsMoves = false
    /// The lanes the robots drive on, painted on the floor.
    var robotLanes = true
    /// The departments' badges (B).
    var showsBadges = true
    /// The small names of places, all of them.
    var showsPlaceNames = false

    static let key = "office.preferences"

    init() {}

    init(from defaults: UserDefaults) {
        guard let data = defaults.data(forKey: Self.key),
            let saved = try? JSONDecoder().decode(OfficePreferences.self, from: data)
        else { return }
        self = saved
    }

    /// A setting that is newer than what was saved starts at its default, and the others stay.
    init(from decoder: any Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        evening = try saved.decodeIfPresent(Int.self, forKey: .evening) ?? evening
        morning = try saved.decodeIfPresent(Int.self, forKey: .morning) ?? morning
        sound = try saved.decodeIfPresent(Bool.self, forKey: .sound) ?? sound
        celebration = try saved.decodeIfPresent(Bool.self, forKey: .celebration) ?? celebration
        opensOnBalcony = try saved.decodeIfPresent(Bool.self, forKey: .opensOnBalcony) ?? opensOnBalcony
        ownerFigure = try saved.decodeIfPresent(Bool.self, forKey: .ownerFigure) ?? ownerFigure
        comfort = try saved.decodeIfPresent(Bool.self, forKey: .comfort) ?? comfort
        pace = min(2, max(0.5, try saved.decodeIfPresent(Double.self, forKey: .pace) ?? pace))
        invertsLook = try saved.decodeIfPresent(Bool.self, forKey: .invertsLook) ?? invertsLook
        looksByMouse = try saved.decodeIfPresent(Bool.self, forKey: .looksByMouse) ?? looksByMouse
        knowsMoves = try saved.decodeIfPresent(Bool.self, forKey: .knowsMoves) ?? knowsMoves
        robotLanes = try saved.decodeIfPresent(Bool.self, forKey: .robotLanes) ?? robotLanes
        showsBadges = try saved.decodeIfPresent(Bool.self, forKey: .showsBadges) ?? showsBadges
        showsPlaceNames = try saved.decodeIfPresent(Bool.self, forKey: .showsPlaceNames) ?? showsPlaceNames
    }

    func save(to defaults: UserDefaults) { defaults.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    var hours: OfficeHours { OfficeHours(evening: evening, morning: morning) }
}
