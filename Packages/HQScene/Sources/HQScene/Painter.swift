import CoreGraphics
import Foundation
import Metal
import RealityKit

/// Draws the stage into a texture: the window's, or one in memory for pictures and tests.
@MainActor public final class Painter {
    public let stage: Stage
    public let device: any MTLDevice
    private let renderer: RealityRenderer
    private let eye = Entity()
    private var shownPhase = -1

    public init(_ stage: Stage) throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
        self.device = device
        self.stage = stage
        renderer = try RealityRenderer()
        renderer.entities.append(stage.root)
        renderer.entities.append(eye)
        renderer.activeCamera = eye
        renderer.cameraSettings.antialiasing = .multisample4X
    }

    private func aim(_ size: CGSize) {
        let lens = stage.camera.lens
        var camera = PerspectiveCameraComponent(
            near: 0.1, far: 900, fieldOfViewInDegrees: Float(lens.height(size) * 180 / .pi))
        camera.fieldOfViewOrientation = .vertical
        eye.components.set(camera)
        eye.look(at: lens.target, from: lens.eye, relativeTo: nil)
        if shownPhase != stage.light.phase, let sky = stage.light.sky {
            shownPhase = stage.light.phase
            renderer.lighting.resource = sky
        }
        renderer.lighting.intensityExponent = stage.light.strength
        renderer.cameraSettings.colorBackground = .color(stage.light.backdrop)
    }

    /// One picture. `done` comes from Metal's own thread when it is finished.
    public func draw(_ texture: any MTLTexture, _ seconds: Double, done: @escaping @Sendable () -> Void) throws {
        aim(CGSize(width: texture.width, height: texture.height))
        let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: texture))
        try renderer.updateAndRender(deltaTime: seconds, cameraOutput: output, onComplete: { _ in done() })
    }

    public func texture(_ wide: Int, _ high: Int) -> (any MTLTexture)? { Self.texture(device, wide, high) }

    static func texture(_ device: any MTLDevice, _ wide: Int, _ high: Int) -> (any MTLTexture)? {
        let kind = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: wide, height: high, mipmapped: false)
        kind.usage = [.renderTarget, .shaderRead]
        kind.storageMode = .shared
        return device.makeTexture(descriptor: kind)
    }

    public func frame(_ texture: any MTLTexture, _ seconds: Double = 1.0 / 60) async throws {
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, any Error>) in
            do { try draw(texture, seconds) { ready.resume() } } catch { ready.resume(throwing: error) }
        }
    }

    /// The office as a picture, after a few frames for the shadows and the sky to settle.
    public func picture(_ wide: Int, _ high: Int) async throws -> CGImage? {
        guard let texture = texture(wide, high) else { return nil }
        for _ in 0..<6 { try await frame(texture) }
        return Self.image(of: texture)
    }

    static func image(of texture: any MTLTexture) -> CGImage? {
        let wide = texture.width, high = texture.height
        var bytes = [UInt8](repeating: 0, count: wide * high * 4)
        texture.getBytes(
            &bytes, bytesPerRow: wide * 4, from: MTLRegionMake2D(0, 0, wide, high), mipmapLevel: 0)
        guard let data = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        return CGImage(
            width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: wide * 4, space: space,
            bitmapInfo: .init(rawValue: info), provider: data, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent)
    }
}
