import AppKit
import Foundation
import Metal
import RealityKit

/// The hall's models and materials, loaded once and copied. A model that is missing becomes a grey block with a note in
/// `missing`, so the office always opens.
@MainActor public final class Pieces {
    let folder: URL
    private var made: [String: Entity] = [:]
    private var materials: [String: any RealityKit.Material] = [:]
    private var textures: [String: TextureResource] = [:]
    public private(set) var missing: [String] = []
    let poses: [String: Pose]
    let anchors: [String: Anchor]

    struct Anchor: Decodable { let arms: [Float]?, face: [Float] }

    /// Reads everything in the folder. Models load side by side; the main thread only puts them together.
    public init(folder: URL) async {
        self.folder = folder
        poses = Pose.read(folder.appending(path: "poses.json"))
        let data = (try? Data(contentsOf: folder.appending(path: "anchors.json"))) ?? Data()
        anchors = (try? JSONDecoder().decode([String: Anchor].self, from: data)) ?? [:]
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
        // The models are read side by side with the pictures on their surfaces.
        var reading: [(String, Task<Entity?, Never>)] = []
        for file in files where file.hasSuffix(".usdc") {
            let place = folder.appending(path: file)
            reading.append((file, Task { @MainActor in try? await Entity(contentsOf: place) }))
        }
        for file in files where file.hasSuffix(".png") {
            let name = String(file.dropLast(4)), raw = name.hasSuffix("_rough") || name.hasSuffix("_metal")
            let options = TextureResource.CreateOptions(
                semantic: raw ? .raw : .color,
                mipmapsMode: name.hasPrefix("palette") ? .none : .allocateAndGenerateAll)
            textures[name] = try? await TextureResource(contentsOf: folder.appending(path: file), options: options)
        }
        for (file, model) in reading {
            guard let entity = await model.value else { continue }
            // People keep their own materials' names: they are tinted one by one.
            if !file.hasPrefix("figure_"), !file.hasPrefix("head_") { paint(entity) }
            made[String(file.dropLast(5))] = entity
        }
    }

    public func copy(_ name: String) -> Entity {
        if let entity = made[name] { return entity.clone(recursive: true) }
        if !missing.contains(name) { missing.append(name) }
        let block = ModelEntity(mesh: .generateBox(size: 0.5), materials: [flat("9A9A96")])
        block.position.y = 0.25
        let holder = Entity()
        holder.addChild(block)
        return holder
    }

    private func paint(_ entity: Entity) {
        if var model = entity.components[ModelComponent.self] {
            let shade = entity.name.contains("_shade")
            model.materials = model.materials.map { material(shade ? "shade" : $0.name ?? "palette") }
            entity.components.set(model)
        }
        entity.children.forEach(paint)
    }

    /// A plain painted surface.
    func flat(_ hex: String, _ roughness: Float = 0.7) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: NSColor(cgColor: .hex(hex)) ?? .gray)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = 0.0
        return material
    }

    /// The concrete where everyone walks: the same, a little darker and warmer.
    var trodden: any RealityKit.Material {
        guard var material = material("concrete") as? PhysicallyBasedMaterial else { return flat("BDBAB1") }
        material.baseColor.tint = NSColor(red: 0.90, green: 0.885, blue: 0.86, alpha: 1)
        return material
    }

    /// Something that is a light itself: a screen's picture, a pad, a lamp.
    func glow(_ hex: String, _ power: Float) -> PhysicallyBasedMaterial {
        var material = flat("000000")
        material.emissiveColor = .init(color: NSColor(cgColor: .hex(hex)) ?? .white)
        material.emissiveIntensity = power
        return material
    }

    func picture(_ image: CGImage, _ power: Float) -> PhysicallyBasedMaterial {
        var material = flat("000000", 0.4)
        if let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            material.emissiveColor = .init(texture: .init(texture))
            material.emissiveIntensity = power
        }
        return material
    }

    /// The people's cloth, skin and hair are tinted copies of these.
    static let clothes: Set = ["skin", "top", "leg", "shoe", "sole", "tee", "collar", "hair", "ink", "lips"]

    func material(_ name: String) -> any RealityKit.Material {
        let base = name.split(separator: ".").first.map(String.init) ?? name
        if let known = materials[base] { return known }
        let new = make(base)
        materials[base] = new
        return new
    }

    private func texture(_ name: String) -> MaterialParameters.Texture? {
        let sampler = MTLSamplerDescriptor()
        (sampler.sAddressMode, sampler.tAddressMode) = (.repeat, .repeat)
        (sampler.minFilter, sampler.magFilter, sampler.mipFilter) = (.linear, .linear, .linear)
        sampler.maxAnisotropy = 8
        return textures[name].map { .init($0, sampler: .init(sampler)) }
    }

    private func make(_ base: String) -> any RealityKit.Material {
        switch base {
        case "shade":  // the roof the overview doesn't draw: seen from above it isn't there, but its shadow is
            var material = PhysicallyBasedMaterial()
            material.faceCulling = .back
            return material
        case "glow":
            var material = flat("000000")
            if let colours = texture("palette") { material.emissiveColor = .init(texture: colours) }
            material.emissiveIntensity = 1.2
            return material
        case "glass":
            var material = flat("CCCCCC", 0.05)
            material.blending = .transparent(opacity: 0.12)
            return material
        case "screen": return flat("0D0D0D", 0.3)
        case _ where Self.clothes.contains(base): return flat("8E8E8A", base == "skin" ? 0.55 : 0.9)
        default: return special(base) ?? surface(base)
        }
    }

    /// Milky glass, water, and the games.
    private func special(_ base: String) -> (any RealityKit.Material)? {
        switch base {
        case "frosted":  // the meeting room's glass while a meeting runs
            var material = flat("EEF3F3", 0.6)
            material.blending = .transparent(opacity: 0.8)
            return material
        case "water":  // it is its own light, by day and at night
            var material = flat("4F9FB0", 0.1)
            material.emissiveColor = .init(color: NSColor(cgColor: .hex("2F7F95")) ?? .cyan)
            material.emissiveIntensity = 0.7
            material.blending = .transparent(opacity: 0.55)
            return material
        case _ where base.hasPrefix("game_"):  // the arcade's own games
            var material = flat("000000", 0.4)
            if let picture = texture(base) { material.emissiveColor = .init(texture: picture) }
            material.emissiveIntensity = 1
            return material
        default: return nil
        }
    }

    private func surface(_ base: String) -> PhysicallyBasedMaterial {
        guard let colours = texture(base) else { return flat("9A9A96") }
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(texture: colours)
        material.roughness = texture(base + "_rough").map { .init(texture: $0) } ?? 0.6
        material.metallic = 0.0
        if base == "palette", let metal = texture("palette_metal") { material.metallic = .init(texture: metal) }
        if base == "tin" { material.faceCulling = .none }
        return material
    }
}

extension Entity {
    func each(_ body: (Entity) -> Void) {
        body(self)
        children.forEach { $0.each(body) }
    }

    /// The first part of that name with something to draw.
    func part(_ name: String) -> Entity? { findEntity(named: name) }

    func tint(_ change: (String) -> PhysicallyBasedMaterial?) {
        each { entity in
            guard var model = entity.components[ModelComponent.self] else { return }
            model.materials = model.materials.map { old in
                let base = old.name?.split(separator: ".").first.map(String.init) ?? ""
                return change(base) ?? old
            }
            entity.components.set(model)
        }
    }
}
