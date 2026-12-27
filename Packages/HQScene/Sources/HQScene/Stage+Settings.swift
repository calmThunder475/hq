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
        public init(
            reducesMotion: Bool = false, celebrates: Bool = true, hours: OfficeHours = OfficeHours(),
            isGentle: Bool = false, pace: Double = 1, isInverted: Bool = false
        ) {
            (self.pace, self.isInverted) = (pace, isInverted)
            self.reducesMotion = reducesMotion
            self.isGentle = isGentle
            self.celebrates = celebrates
            self.hours = hours
        }
    }
}
