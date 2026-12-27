import HQRuntime

/// What the last full look at the office was of. While it stays the same, reading everything again every two seconds
/// only costs power: a quiet office is read in full every 30.
struct Glance: Equatable {
    let stillness: Int
    let place: Place
    let chosen: String?
    let staffShown: Bool
}

extension AppModel {
    /// Nothing moves, nothing was written and the owner looks at the same thing. What goes by the clock still runs.
    func isStill(_ office: Office) async -> Bool {
        guard let stillness = await office.stillness else {
            lastGlance = nil
            return false
        }
        let glance = Glance(
            stillness: stillness, place: place, chosen: hall.selected, staffShown: staffShown || showNewGoal)
        guard glance == lastGlance else {
            lastGlance = glance
            return false
        }
        checkNight(office)
        showOffice()
        return true
    }
}
