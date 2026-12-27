import CoreGraphics
import Foundation
import HQBuilding
import Metal
import RealityKit

/// Small pictures of the employees' faces, for lists and cards. They are drawn from the office's own models, once each.
@MainActor final class Portraits {
    static let side = 96
    static let backdrop = "DAD7CF"
    private let renderer: RealityRenderer
    private let device: any MTLDevice
    private let pieces: Pieces
    private let faces: [Robot.Face: PhysicallyBasedMaterial]
    private let eye = Entity()

    init(_ stage: Stage, _ device: any MTLDevice) throws {
        (pieces, faces, self.device) = (stage.pieces, stage.faces, device)
        renderer = try RealityRenderer()
        renderer.entities.append(eye)
        renderer.activeCamera = eye
        renderer.cameraSettings.antialiasing = .multisample4X
        renderer.cameraSettings.colorBackground = .color(.hex(Self.backdrop))
        renderer.lighting.resource = stage.light.day
        let sun = Entity()
        sun.components.set(DirectionalLightComponent(color: .white, intensity: 2600))
        sun.look(at: .zero, from: Vec(-1.2, 1.6, -2), relativeTo: nil)
        renderer.entities.append(sun)
    }

    func draw(_ worker: Worker) async throws -> CGImage? {
        guard let texture = Painter.texture(device, Self.side, Self.side) else { return nil }
        let body: any Body = worker.look == .human ? Human(worker, pieces) : Robot(worker, pieces, faces)
        // They look along -z, at the camera.
        body.show(
            Figure(id: worker.id, look: worker.look, at: Spot(Point(0, 0), facing: 0)),
            Beat(time: 0, passed: 0, still: true))
        renderer.entities.append(body.root)
        defer { renderer.entities.removeAll { $0 == body.root } }
        let face = body.root.convert(position: body.face, to: nil)
        let isHuman = worker.look == .human
        var camera = PerspectiveCameraComponent(near: 0.05, far: 20, fieldOfViewInDegrees: isHuman ? 17 : 22)
        camera.fieldOfViewOrientation = .vertical
        eye.components.set(camera)
        eye.look(at: face, from: face + Vec(isHuman ? -0.42 : -0.3, 0.08, -1.3), relativeTo: nil)
        for _ in 0..<3 { try await frame(texture) }
        return Painter.image(of: texture)
    }

    private func frame(_ texture: any MTLTexture) async throws {
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, any Error>) in
            do {
                let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
                try renderer.updateAndRender(
                    deltaTime: 1.0 / 60, cameraOutput: output, onComplete: { _ in ready.resume() })
            } catch { ready.resume(throwing: error) }
        }
    }
}

extension HallModel {
    /// Someone's face, or nil until it is drawn. Copies of a role share one.
    public func portrait(of worker: Worker) -> CGImage? { portraits[Self.portraitKey(worker)] }

    static func portraitKey(_ worker: Worker) -> String { "\(worker.role) \(worker.look.rawValue)" }

    /// Draws a face that isn't there yet, one after another.
    public func drawPortrait(of worker: Worker) async {
        let key = Self.portraitKey(worker)
        guard portraits[key] == nil, !drawing.contains(key), let painter else { return }
        drawing.insert(key)
        let before = lastPortrait
        let task = Task { @MainActor in
            await before?.value
            if portraitist == nil { portraitist = try? Portraits(painter.stage, painter.device) }
            portraits[key] = try? await portraitist?.draw(worker)
            drawing.remove(key)
        }
        lastPortrait = task
        await task.value
    }
}
