import CoreGraphics
import HQBuilding
import Testing
import simd

@testable import HQScene

@Suite struct LensTests {
    static let window = CGSize(width: 1280, height: 800)
    static let world: Camera.World = {
        let building = Building.opening()
        return Camera.World(building: building, ways: building.ways)
    }()

    @Test func aPlaceAndItsPointInThePictureAgree() throws {
        for lens in [Camera.away, Camera.balcony, Camera.overview(front: -17.3)] {
            for place in [Vec(0, 0, -20), Vec(-8, 0, -30), Vec(6, 0, -12)] {
                guard let seen = lens.project(place, Self.window) else { continue }
                let floor = try #require(lens.floor(seen.point, Self.window))
                #expect(simd_distance(floor, place) < 0.02)
            }
        }
        #expect(Camera.away.project(Vec(17.4, 63.5, 80), Self.window) == nil)
    }

    @Test(arguments: 0...4) func theWholeFloorIsInTheOverviewHoweverLongTheHall(rows: Int) throws {
        let front = FloorPlan.front(rows: rows), size = CGSize(width: 1000, height: 720)
        let lens = Camera.overview(front: front)
        for east in [FloorPlan.west, FloorPlan.east, Wing.east] {
            // The wing doesn't grow with the hall.
            for far in [(east == Wing.east ? 0 : front) + 0.4, FloorPlan.long] {
                let point = try #require(lens.project(Vec(Point(east, far), 0), size)).point
                #expect(point.x > 0 && point.x < size.width)
                // The approved picture cuts the empty corner off by a little; a longer hall is cut no more.
                #expect(point.y > 0 && point.y < size.height * 1.08)
            }
        }
        #expect(!lens.isInside(front: front))
    }

    private func settle(_ camera: inout Camera) {
        for _ in 0..<180 { camera.step(1.0 / 30, in: Self.world) }
    }

    @Test(arguments: 0..<30) func escAlwaysEndsInTheOverview(seed: Int) {
        var numbers = Numbers(seed: UInt64(seed) + 1), camera = Camera(opensOnBalcony: seed.isMultiple(of: 2))
        for _ in 0..<25 {
            let amount = Double.random(in: -200...200, using: &numbers)
            switch Int.random(in: 0..<8, using: &numbers) {
            case 0: camera.show(camera.view == .overview ? .walk : .overview, in: Self.world)
            case 1: camera.watch("ceo", at: Vec(2, 0.9, -21))
            case 2: camera.drag(amount, amount / 2)
            case 3: camera.pan(amount, -amount, in: Self.world)
            case 4: camera.zoom(1 + amount / 400, in: Self.world)
            case 5: camera.drive = .init(forward: amount / 200, side: 1)
            case 6: camera.passOn(to: "intern", at: Vec(-3, 0.9, -8))
            default: camera.step(abs(amount) / 400, in: Self.world)
            }
        }
        camera.reset()
        settle(&camera)
        #expect(camera.lens == Camera().lens)
        #expect(!camera.isMoving && camera.isHome && camera.view == .overview && camera.watching == nil)
    }

    @Test func theViewsEaseAndFadeWithReduceMotion() {
        var camera = Camera()
        camera.show(.walk, in: Self.world)
        camera.step(0.3, in: Self.world)
        #expect(camera.isMoving && camera.lens.eye.y > 3)
        settle(&camera)
        #expect(camera.lens.eye.y < 1.7 && camera.lens.isInside(front: 0))
        var still = Self.world
        still.isStill = true
        let before = camera.lens
        camera.show(.overview, in: still)
        var seen: [Lens] = []
        for _ in 0..<40 {
            camera.step(1.0 / 60, in: still)
            if seen.last != camera.lens { seen.append(camera.lens) }
        }
        #expect(seen == [before, Camera().lens] && camera.veil == 0 && !camera.isMoving)
    }

    @Test func itOpensOnTheBalconyAndEasesOnceToTheOverview() {
        var camera = Camera(opensOnBalcony: true)
        #expect(camera.lens == Camera.balcony)
        settle(&camera)
        #expect(camera.lens == Camera().lens)
    }

    @Test func theCameraKeepsStillWhenTheHallGrowsUnlessItIsHome() {
        var home = Camera(), away = Camera()
        away.drag(40, 0)
        settle(&away)
        let before = away.lens
        home.fit(front: -8.6)
        away.fit(front: -8.6)
        #expect(home.isMoving && !away.isMoving && away.lens == before)
    }

    @Test func nobodyWalksThroughTheWalls() {
        var camera = Camera()
        camera.show(.walk, in: Self.world)
        settle(&camera)
        camera.drive = .init(forward: 1, side: 0.6, isFast: true)
        for _ in 0..<900 { camera.step(1.0 / 30, in: Self.world) }
        #expect(camera.lens.isInside(front: 0))
    }
}

/// Repeatable random numbers.
struct Numbers: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
