import Foundation
import HQBuilding
import RealityKit

/// The owner's own figure, off unless they turn it on. It stands where the owner is looking in the app, and fades from
/// place to place: nothing about the owner is recorded for it.
@MainActor final class Owner {
    let root = Entity()
    private let body: Human
    private var spot: Spot?
    private(set) var goal: Spot?
    private var presence = 0.0

    init(_ pieces: Pieces) {
        body = Human(
            Worker(id: "owner", role: "owner", department: .people, look: .human), pieces,
            as: Person(skin: 1, hair: 3, cut: .short, outfit: .knit))
        root.addChild(body.root)
        root.isEnabled = false
    }

    var isMoving: Bool { spot != goal || (spot != nil && presence < 1) }

    func go(to next: Spot?) { goal = next }

    func step(_ beat: Beat) {
        guard isMoving || spot != nil else { return }
        if spot != goal {
            presence = beat.still ? 0 : max(0, presence - beat.passed / 0.4)
            if presence <= 0 { spot = goal }
        } else {
            presence = beat.still ? 1 : min(1, presence + beat.passed / 0.4)
        }
        root.isEnabled = spot != nil && presence > 0
        guard let spot else { return }
        let figure = Figure(id: "owner", look: .human, at: spot, presence: presence)
        body.show(figure, beat)
    }
}
