import HQBuilding

extension Stage {
    public struct Settings: Hashable, Sendable {
        public var reducesMotion = false
        public var celebrates = true
        public var hours = OfficeHours()
        /// Slower walking, flying and turning.
        public var isGentle = false
        /// The owner's speed: 1 is 2.5 metres a second on foot and 8 in the air.
        public var pace = 1.0
        /// Dragging right looks left, and down looks up.
        public var isInverted = false
        /// The robots' lanes on the floor.
        public var showsLanes = true
        public init(
            reducesMotion: Bool = false, celebrates: Bool = true, hours: OfficeHours = OfficeHours(),
            isGentle: Bool = false, pace: Double = 1, isInverted: Bool = false, showsLanes: Bool = true
        ) {
            (self.pace, self.isInverted, self.showsLanes) = (pace, isInverted, showsLanes)
            self.reducesMotion = reducesMotion
            self.isGentle = isGentle
            self.celebrates = celebrates
            self.hours = hours
        }
    }
}

extension Stage {
    func showLanes(_ isShown: Bool) {
        guard hall.lanes.root.isEnabled != isShown else { return }
        hall.lanes.root.isEnabled = isShown
        stir(for: 0.1)
    }

    /// The paint shines only beside robots that drive.
    func lightLanes(under figures: [Figure]) {
        hall.lanes.light(
            figures.filter { $0.look != .human && $0.isMoving && $0.presence > 0.5 && $0.spot.deck == .hall }
                .map(\.spot.point))
    }
}
