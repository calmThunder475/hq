import HQBuilding

/// The dog and the drone, each beside someone, and whom the lift follows.
extension Stage {
    func dogSpot() -> Spot? {
        owner.goal?.offset(0.7, -0.3) ?? longest?.offset(0.95, -0.95, turn: 70)
    }

    /// On the other side of the chair, out of the way of the hands.
    func droneSpot() -> Spot? { longest?.offset(-0.95, -0.55, turn: -60) }

    /// The desk of whoever has worked longest without a break.
    private var longest: Spot? {
        let working = Set(doing.filter { $0.value.isBusy && $0.value.place == .desk }.keys)
        let longest = scene.jobs.filter { working.contains($0.worker) }.min {
            ($0.since, $0.task) < ($1.since, $1.task)
        }
        return longest.flatMap { crowd.building.desk(of: $0.worker)?.spot }
    }

    // MARK: The lift

    /// A robot on the platform, then the owner beside it, then the hall.
    var liftGoal: Double {
        let shaft = FloorPlan.Place.lift.center
        if let rider = crowd.figures.values.first(where: { $0.isMoving && $0.spot.point.distance(to: shaft) < 0.4 }) {
            return rider.height
        }
        if isRidingInTheAir { return max(0, Double(camera.lens.eye.y - Camera.hover)) }
        guard camera.view == .walk else { return 0 }
        if camera.walker.isInLift { return Double(camera.lens.eye.y - Camera.eyes) }
        return camera.walker.point.distance(to: Wing.shaft) < 3 ? camera.walker.deck.height : 0
    }
    /// The platform comes along under someone who flies, too.
    private var isRidingInTheAir: Bool {
        guard camera.view == .fly, case .ride = camera.journey else { return false }
        return true
    }
    var isRiding: Bool {
        (camera.view == .walk && camera.walker.isInLift) || isRidingInTheAir
            || crowd.figures.values.contains {
                $0.isMoving && $0.spot.point.distance(to: FloorPlan.Place.lift.center) < 0.4
            }
    }
}
