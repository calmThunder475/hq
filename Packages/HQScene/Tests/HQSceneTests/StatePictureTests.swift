import AppKit
import CoreGraphics
import Foundation
import HQBuilding
import RealityKit
import Testing

@testable import HQScene

/// Every state, as a person and as a robot, against its reference picture in `Pictures/`. After a change to the look,
/// remake them with `HQ_RECORD=1 swift test --filter StatePictureTests` and look at them before committing.
@MainActor @Suite(.serialized) struct StatePictureTests {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Pictures")
    /// The picture is drawn larger, and only its middle, where the watched one is, is kept.
    static let wide = 150, high = 170
    static let states = [
        "typing", "reading", "thinking", "quiet", "paused", "waiting", "talking", "training", "stuck", "asleep",
        "unknown", "resting",
    ]

    private func scene(_ state: String, _ worker: String) -> OfficeScene {
        let now = StageTests.noon
        var scene = OfficeScene()
        func job(_ kind: OfficeScene.Job.State) {
            scene.jobs = [.init(goal: "g", task: "t", title: "t", worker: worker, state: kind, since: now)]
        }
        func run(_ activity: OfficeScene.Activity, heard: Date = now, tool: Bool = true) {
            job(.working)
            scene.runs = [
                .init(
                    id: "r", goal: "g", task: "t", worker: worker, activity: activity, heard: heard, toolRunning: tool)
            ]
        }
        let jobs: [String: OfficeScene.Job.State] = [
            "paused": .working, "waiting": .waiting, "talking": .working, "stuck": .stuck, "asleep": .asleep,
            "unknown": .unknown,
        ]
        if let kind = jobs[state] { job(kind) }
        switch state {
        case "typing": run(.typing)
        case "reading": run(.reading)
        case "thinking": run(.thinking)
        case "quiet": run(.typing, heard: now - 60, tool: false)
        case "paused": scene.paused = true
        case "waiting":
            scene.parcels = [.init(id: "p", kind: .question, goal: "g", task: "t", worker: worker, title: "Which?")]
        case "talking": scene.meetings = [.init(id: "m", workers: [worker])]
        case "training": scene.training = [worker]
        default: break
        }
        return scene
    }

    @Test(arguments: ["tech_lead", "backend_developer"]) func everyStateLooksAsApproved(worker: String) async throws {
        let isRecording = ProcessInfo.processInfo.environment["HQ_RECORD"] != nil
        let stage = await Stage(.opening(), await Shared.pieces()), painter = try Painter(stage)
        var seen: [String: [UInt8]] = [:]
        for state in Self.states {
            _ = stage.show(
                scene(state, worker), building: .opening(), settings: .init(reducesMotion: true), now: StageTests.noon,
                calendar: StageTests.calendar)
            stage.goHome()
            for _ in 0..<40 { stage.step(1.0 / 20) }
            stage.watch(worker)
            for _ in 0..<40 { stage.step(1.0 / 20) }
            if stage.crowd.figures[worker]?.look == .toolbot {
                // From the other side where the door or the simulator's frame would stand in between.
                Self.goInFront(of: worker, stage, side: ["waiting": -100, "training": 0][state] ?? 25)
            }
            for _ in 0..<40 { stage.step(1.0 / 20) }
            let whole = try #require(try await painter.picture(640, 460))
            let image = try #require(
                whole.cropping(
                    to: CGRect(x: 320 - Self.wide / 2, y: 230 - Self.high / 2, width: Self.wide, height: Self.high)))
            let file = Self.folder.appending(path: "\(worker)-\(state).png")
            if isRecording {
                let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try data.write(to: file)
                continue
            }
            let reference = try #require(
                NSImage(contentsOf: file)?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            let now = try Self.pixels(image), far = Self.difference(now, try Self.pixels(reference))
            #expect(far < Self.tolerance, "\(worker), \(state): \(far)")
            seen[state] = now
        }
        // The poses that say different things are further apart than the tolerance, so a wrong one can't pass.
        let poses = ["typing", "thinking", "paused", "stuck", "asleep"].compactMap { state in
            seen[state].map { (state, $0) }
        }
        for (index, one) in poses.enumerated() {
            for other in poses.dropFirst(index + 1) {
                let far = Self.difference(one.1, other.1)
                #expect(far > Self.tolerance * 1.5, "\(worker): \(one.0) and \(other.0) look alike: \(far)")
            }
        }
    }

    /// A little to the side of the face, where a robot's state is.
    private static func goInFront(of worker: String, _ stage: Stage, side: Double) {
        let way = stage.camera.lens.eye - stage.camera.lens.target
        let facing = stage.crowd.figures[worker]?.spot.facing ?? 0
        let turn = (facing + 180 + side) * .pi / 180 - atan2(Double(way.x), Double(way.z))
        stage.camera.drag(-remainder(turn, 2 * .pi) / 0.005, -60)
    }

    /// The mean difference of a colour, of 255. Two drawings of the same thing stay well below it.
    static let tolerance = 0.12
    private static func difference(_ one: [UInt8], _ other: [UInt8]) -> Double {
        Double(zip(one, other).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(max(one.count, 1))
    }

    /// Red, green and blue of every pixel.
    private static func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: wide * high * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: &bytes, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: high))
        return bytes.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)
    }
}
