// Placeholder employee and furniture sprites for the art-direction samples.
import SwiftUI

enum Hair: Sendable { case short, long, bun, spiky, cap }
enum Pose: Sendable { case idle, typing, reading, stuck, sleeping, wave }

/// One employee's look: a shirt colour plus a hair shape (no two share both).
struct Look: Sendable {
    var shirt: Px
    var hair: Hair
    var hairColor: Px
    var trousers: Px = .night
}

enum Sprites {
    /// A front-facing employee, 16 wide and `height` (24 or 32) tall, outlined in ink.
    static func character(_ look: Look, pose: Pose, height: Int = 24) -> Sprite {
        let tall = height >= 32
        let headTop = pose == .sleeping ? (tall ? 6 : 5) : 2
        let headH = tall ? 9 : 7
        let bodyTop = (tall ? 11 : 9) + 1
        let bodyBottom = tall ? 21 : 16
        let legBottom = height - 3
        var s = Sprite(width: 16, height: height)
        let skin = Px.woodLight

        // Legs and shoes first so the body overlaps them.
        s.fill(5, bodyBottom + 1, 7, legBottom, look.trousers)
        s.fill(8, bodyBottom + 1, 10, legBottom, look.trousers.shade)
        s.fill(4, legBottom + 1, 6, legBottom + 1, .umber)
        s.fill(9, legBottom + 1, 11, legBottom + 1, .umber)

        // Body with its shaded right side (light comes from the window, top left).
        s.fill(4, bodyTop - 1, 11, bodyBottom, look.shirt)
        s.fill(10, bodyTop, 11, bodyBottom, look.shirt.shade)

        // Head.
        let headBottom = headTop + headH - 1
        s.fill(5, headTop, 10, headBottom, skin)
        s.fill(10, headTop + 2, 10, headBottom, .wood)
        let eyeY = headTop + (tall ? 5 : 4)
        if pose == .sleeping {
            s[6, eyeY] = .umber; s[9, eyeY] = .umber
        } else {
            s[6, eyeY] = .ink; s[9, eyeY] = .ink
        }
        hair(&s, look, top: headTop, bottom: headBottom)

        // Arms tell the state, readable from the silhouette alone.
        let armTop = bodyTop
        switch pose {
        case .idle:
            s.fill(3, armTop, 3, bodyBottom - 1, look.shirt)
            s.fill(12, armTop, 12, bodyBottom - 1, look.shirt.shade)
            s[3, bodyBottom] = skin; s[12, bodyBottom] = skin
        case .typing:
            s.fill(3, armTop, 3, armTop + 3, look.shirt)
            s.fill(12, armTop, 12, armTop + 3, look.shirt.shade)
            s.fill(4, armTop + 4, 6, armTop + 4, skin)
            s.fill(9, armTop + 4, 11, armTop + 4, skin)
        case .reading:
            s.fill(3, armTop, 3, armTop + 3, look.shirt)
            s.fill(12, armTop, 12, armTop + 2, look.shirt.shade)
            s.fill(8, armTop, 13, armTop + 4, .highlight) // the paper
            s.fill(9, armTop + 1, 12, armTop + 1, .wallShade)
            s.fill(9, armTop + 3, 11, armTop + 3, .wallShade)
            s[7, armTop + 4] = skin
        case .stuck:
            s.fill(3, headTop + 1, 3, armTop + 1, look.shirt)
            s.fill(12, headTop + 1, 12, armTop + 1, look.shirt.shade)
            s[4, headTop] = skin; s[11, headTop] = skin
        case .sleeping:
            s.fill(3, headBottom + 1, 12, headBottom + 2, look.shirt) // folded arms under the head
        case .wave:
            s.fill(3, armTop, 3, bodyBottom - 1, look.shirt)
            s[3, bodyBottom] = skin
            s.fill(12, headTop + 2, 12, armTop, look.shirt.shade)
            s.fill(12, headTop, 13, headTop + 1, skin)
        }
        return s.outlined()
    }

    private static func hair(_ s: inout Sprite, _ look: Look, top: Int, bottom: Int) {
        let c = look.hairColor
        switch look.hair {
        case .short:
            s.fill(5, top, 10, top + 1, c); s[5, top + 2] = c; s[10, top + 2] = c
        case .long:
            s.fill(5, top, 10, top + 1, c); s.fill(4, top + 1, 4, bottom, c); s.fill(11, top + 1, 11, bottom, c)
        case .bun:
            s.fill(5, top, 10, top + 1, c); s.fill(7, top - 2, 8, top - 1, c)
        case .spiky:
            s.fill(5, top, 10, top + 1, c); s[5, top - 1] = c; s[7, top - 1] = c; s[9, top - 1] = c
        case .cap:
            s.fill(5, top, 10, top + 1, c); s.fill(10, top + 1, 12, top + 1, c.shade)
        }
    }

    /// A desk two tiles wide, seen from the front, with a monitor turned toward its owner.
    static func desk(withMonitor: Bool = true) -> Sprite {
        var s = Sprite(width: 32, height: 18)
        s.fill(0, 6, 31, 8, .woodLight)       // top
        s.fill(0, 9, 31, 9, .wood)            // lip shadow
        s.fill(1, 10, 30, 15, .wood)          // front panel
        s.fill(2, 11, 14, 14, .woodDark)      // drawer recess
        s.fill(7, 12, 9, 12, .woodLight)      // handle
        s.fill(1, 16, 2, 17, .woodDark); s.fill(29, 16, 30, 17, .woodDark)
        s.fill(0, 5, 31, 5, .woodDark); s.fill(0, 6, 0, 8, .woodDark); s.fill(31, 6, 31, 8, .woodDark)
        if withMonitor {
            s.fill(19, 0, 28, 4, .ink)        // monitor back (it faces the employee)
            s.fill(20, 1, 27, 3, .umber)
            s.fill(23, 5, 24, 5, .ink)
            s.fill(4, 4, 8, 5, .highlight)    // papers
            s.fill(5, 4, 7, 4, .wall)
        }
        return s
    }

    static func floorTile(_ variant: Int) -> Sprite {
        // Warm carpet tiles: calm enough that wood desks and people stand out.
        var s = Sprite(width: 16, height: 16)
        s.fill(0, 0, 15, 15, .wallShade)
        s.fill(0, 15, 15, 15, .wall)
        s.fill(15, 0, 15, 15, .wall)
        if variant % 3 == 0 { s[5, 6] = .wall; s[11, 10] = .wall }
        return s
    }

    static func wallTile(bottom: Bool) -> Sprite {
        var s = Sprite(width: 16, height: 16)
        s.fill(0, 0, 15, 15, .wall)
        if bottom {
            s.fill(0, 12, 15, 12, .wallShade)
            s.fill(0, 13, 15, 15, .woodDark) // skirting
        }
        return s
    }

    static func window() -> Sprite {
        var s = Sprite(width: 28, height: 22)
        s.fill(0, 0, 27, 21, .woodDark)
        s.fill(2, 2, 12, 19, .window); s.fill(15, 2, 25, 19, .window)
        s.fill(2, 2, 12, 4, .screen); s.fill(15, 2, 25, 4, .screen) // sky gradient, 2 steps
        s[4, 7] = .highlight; s[5, 6] = .highlight; s[17, 7] = .highlight; s[18, 6] = .highlight
        s.fill(0, 20, 27, 21, .woodLight) // sill
        return s
    }

    static func plant() -> Sprite {
        Sprite([
            "....ll..l....",
            "..l.LlLlL.l..",
            ".lLLlLLLlLLl.",
            "..LdLLdLLdL..",
            ".dLdddLdddLd.",
            "..dd.dd.dd...",
            "...bbbbbbb...",
            "...bBBBBBb...",
            "....bBBBb....",
            "....bbbbb....",
        ], ["l": .leafLight, "L": .leaf, "d": .leafDark, "b": .woodDark, "B": .brick])
    }

    static func coffeeMachine() -> Sprite {
        Sprite([
            "kkkkkkkkkk",
            "kuuuuuuuuk",
            "kusssuuauk",
            "kuuuuuuuuk",
            "kukkkkkkuk",
            "kuk....kuk",
            "kuk.hh.kuk",
            "kuk.hh.kuk",
            "kuuuuuuuuk",
            "kkkkkkkkkk",
        ], ["k": .ink, "u": .umber, "s": .screen, "a": .lamp, "h": .highlight])
    }

    static func bookshelf() -> Sprite {
        var s = Sprite(width: 24, height: 28)
        s.fill(0, 0, 23, 27, .woodDark)
        let books: [Px] = [.brick, .window, .leaf, .lamp, .wallShade, .night, .leafLight, .brick]
        for shelf in 0..<3 {
            let y0 = 2 + shelf * 9
            s.fill(2, y0, 21, y0 + 6, .umber)
            var x = 2
            for (i, b) in books.enumerated() where x < 21 {
                let w = i % 3 == 0 ? 3 : 2
                let top = y0 + (i % 2)
                s.fill(x, top, min(x + w - 1, 21), y0 + 6, books[(i + shelf * 3) % books.count])
                x += w + (i % 4 == 0 ? 1 : 0)
                _ = b
            }
            s.fill(1, y0 + 7, 22, y0 + 7, .wood)
        }
        return s
    }

    static func meetingTable() -> Sprite {
        var s = Sprite(width: 48, height: 22)
        s.fill(2, 4, 45, 13, .woodLight)
        s.fill(2, 14, 45, 15, .wood)
        s.fill(1, 3, 46, 3, .woodDark); s.fill(1, 4, 1, 15, .woodDark); s.fill(46, 4, 46, 15, .woodDark)
        s.fill(1, 16, 46, 16, .woodDark)
        s.fill(4, 17, 5, 21, .woodDark); s.fill(42, 17, 43, 21, .woodDark)
        s.fill(18, 6, 26, 10, .highlight) // a plan on the table
        s.fill(19, 7, 25, 7, .wallShade); s.fill(19, 9, 23, 9, .wallShade)
        return s
    }

    static func rug(width: Int, height: Int) -> Sprite {
        var s = Sprite(width: width, height: height)
        s.fill(0, 0, width - 1, height - 1, .leafDark)
        s.fill(2, 2, width - 3, height - 3, .leaf)
        for x in stride(from: 4, to: width - 4, by: 4) { s[x, 1] = .leafLight; s[x, height - 2] = .leafLight }
        return s
    }

    static func lampOnDesk() -> Sprite {
        Sprite([
            ".aaaa.",
            "aaaaaa",
            "..k...",
            "..k...",
            ".kkk..",
        ], ["a": .lamp, "k": .ink])
    }

    // MARK: Status bubbles, all from the palette.

    enum Bubble: Sendable { case needsYou, zzz, cloud, unknown }

    static func bubble(_ b: Bubble) -> Sprite {
        switch b {
        case .needsYou:
            Sprite([
                ".kkkkkkk.",
                "khhhahhhk",
                "khhhahhhk",
                "khhhahhhk",
                "khhhhhhhk",
                "khhhahhhk",
                ".kkkkkkk.",
                "...kk....",
                "...k.....",
            ], ["k": .ink, "h": .highlight, "a": .lamp])
        case .zzz:
            Sprite([
                "......www",
                ".......w.",
                "......www",
                "..www....",
                "...w.....",
                "..www....",
            ], ["w": .window])
        case .cloud:
            Sprite([
                "...rrr.rr...",
                ".rrRRRrRRrr.",
                "rRRRRRRRRRRr",
                "rRRRhRRhRRRr",
                ".rRRRRRRRRr.",
                "..rr.rr.rr..",
            ], ["r": .woodDark, "R": .brick, "h": .highlight])
        case .unknown:
            Sprite([
                ".sss.",
                "s...s",
                "...s.",
                "..s..",
                ".....",
                "..s..",
            ], ["s": .wallShade])
        }
    }
}
