// Pixel-art primitives for the M0 art-direction previews: the 16-colour palette, sprites built on a
// pixel grid, palette swaps for time of day, and a canvas that draws at whole-number scale only.
// These are placeholders drawn in code to settle proportions (gate 1 Q5). Real art is drawn in
// Pixelorama in M5, following DESIGN.md "Sprite and office rules".
import SwiftUI

/// The 16 `px-*` colours. Nothing else is allowed in the office.
enum Px: UInt8, CaseIterable, Sendable {
    case ink, umber, woodDark, wood, woodLight, wall, wallShade, leafDark, leaf, leafLight
    case night, window, screen, lamp, brick, highlight

    var hex: UInt32 {
        switch self {
        case .ink: 0x1E1A1D
        case .umber: 0x3A2F2A
        case .woodDark: 0x6B4A33
        case .wood: 0x9A6B45
        case .woodLight: 0xC99A68
        case .wall: 0xE3D6BE
        case .wallShade: 0xB8A88E
        case .leafDark: 0x2F5B3A
        case .leaf: 0x4F8A4C
        case .leafLight: 0x8DBF63
        case .night: 0x2B3D5C
        case .window: 0x6E9CC4
        case .screen: 0x8FC9C0
        case .lamp: 0xE8A33D
        case .brick: 0xC2493B
        case .highlight: 0xFFF6E0
        }
    }

    var color: Color { Color(hex: hex) }

    /// One step darker on its own ramp (shadows shift toward umber or night, never grey).
    var shade: Px {
        switch self {
        case .highlight: .wall
        case .wall: .wallShade
        case .wallShade: .wood
        case .woodLight: .wood
        case .wood: .woodDark
        case .woodDark: .umber
        case .leafLight: .leaf
        case .leaf: .leafDark
        case .leafDark: .night
        case .screen: .window
        case .window: .night
        case .lamp: .wood
        case .brick: .woodDark
        case .night, .umber, .ink: .ink
        }
    }

    /// The night palette state: a swap, not an overlay. Lamp pools keep the day colours.
    var night: Px {
        switch self {
        case .highlight: .wallShade
        case .wall: .wood
        case .wallShade: .woodDark
        case .woodLight: .wood
        case .wood: .woodDark
        case .woodDark: .umber
        case .leafLight: .leaf
        case .leaf: .leafDark
        case .leafDark: .night
        case .window: .night
        case .brick: .woodDark
        case .screen, .lamp, .night, .umber, .ink: self
        }
    }
}

/// A rectangular grid of optional palette indices (nil is transparent).
struct Sprite: Sendable {
    let width: Int, height: Int
    var pixels: [Px?]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        pixels = Array(repeating: nil, count: width * height)
    }

    /// Builds a sprite from rows of characters; each character names a colour in `key`.
    init(_ rows: [String], _ key: [Character: Px]) {
        width = rows.map(\.count).max() ?? 0
        height = rows.count
        pixels = []
        for row in rows {
            let chars = Array(row)
            for x in 0..<width { pixels.append(x < chars.count ? key[chars[x]] : nil) }
        }
    }

    subscript(x: Int, y: Int) -> Px? {
        get { (0..<width).contains(x) && (0..<height).contains(y) ? pixels[y * width + x] : nil }
        set { if (0..<width).contains(x) && (0..<height).contains(y) { pixels[y * width + x] = newValue } }
    }

    mutating func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ c: Px) {
        for y in y0...y1 { for x in x0...x1 { self[x, y] = c } }
    }

    /// Stamps another sprite on top; transparent pixels don't overwrite.
    mutating func stamp(_ s: Sprite, at ox: Int, _ oy: Int, flipped: Bool = false) {
        for y in 0..<s.height {
            for x in 0..<s.width {
                if let c = s[flipped ? s.width - 1 - x : x, y] { self[ox + x, oy + y] = c }
            }
        }
    }

    /// Selective outline: transparent pixels touching the shape become `c` (characters use ink).
    func outlined(_ c: Px = .ink) -> Sprite {
        var out = self
        for y in 0..<height {
            for x in 0..<width where self[x, y] == nil {
                if self[x - 1, y] != nil || self[x + 1, y] != nil || self[x, y - 1] != nil || self[x, y + 1] != nil {
                    out[x, y] = c
                }
            }
        }
        return out
    }
}

/// Draws a sprite at a whole-number scale, merging horizontal runs into one rectangle each.
/// `nightPools` switches to the night palette outside the given lamp pools (centre, radius in pixels).
struct PixelCanvas: View {
    let sprite: Sprite
    var scale: Int = 2
    var nightPools: [(x: Int, y: Int, r: Int)]? = nil

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, _ in
            let s = CGFloat(scale)
            for y in 0..<sprite.height {
                var x = 0
                while x < sprite.width {
                    guard let c = mapped(x, y) else { x += 1; continue }
                    var end = x + 1
                    while end < sprite.width, mapped(end, y) == c { end += 1 }
                    ctx.fill(Path(CGRect(x: CGFloat(x) * s, y: CGFloat(y) * s, width: CGFloat(end - x) * s, height: s)),
                             with: .color(c.color))
                    x = end
                }
            }
        }
        .frame(width: CGFloat(sprite.width * scale), height: CGFloat(sprite.height * scale))
    }

    private func mapped(_ x: Int, _ y: Int) -> Px? {
        guard let c = sprite[x, y] else { return nil }
        guard let pools = nightPools else { return c }
        for p in pools {
            let d2 = (x - p.x) * (x - p.x) + (y - p.y) * (y - p.y)
            if d2 <= p.r * p.r { return c }
            // Two-step pool edge: an ordered-dither ring, no blending.
            let outer = p.r + 6
            if d2 <= outer * outer, (x + y) % 2 == 0 { return c }
        }
        return c.night
    }
}
