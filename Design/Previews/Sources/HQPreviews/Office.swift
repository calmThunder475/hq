// The office and the three art-direction samples for gate 1 (Q5: 16×24 or 16×32 characters).
import SwiftUI

/// The default roster (all 10 seats, Developer ×2), with each employee's look.
struct Employee: Identifiable, Sendable {
    let id: String
    let role: String
    let look: Look

    static let roster: [Employee] = [
        .init(id: "CEO", role: "Orchestrator", look: Look(shirt: .night, hair: .short, hairColor: .umber, trousers: .umber)),
        .init(id: "Product", role: "Product lead", look: Look(shirt: .leaf, hair: .long, hairColor: .woodDark)),
        .init(id: "Tech lead", role: "Tech lead", look: Look(shirt: .window, hair: .cap, hairColor: .ink)),
        .init(id: "Dev", role: "Developer", look: Look(shirt: .screen, hair: .spiky, hairColor: .ink)),
        .init(id: "Dev 2", role: "Developer", look: Look(shirt: .leafLight, hair: .short, hairColor: .woodDark)),
        .init(id: "Designer", role: "Designer", look: Look(shirt: .highlight, hair: .bun, hairColor: .umber)),
        .init(id: "QA", role: "QA", look: Look(shirt: .wood, hair: .short, hairColor: .ink)),
        .init(id: "Researcher", role: "Researcher", look: Look(shirt: .leafDark, hair: .long, hairColor: .ink)),
        .init(id: "Writer", role: "Writer", look: Look(shirt: .wallShade, hair: .bun, hairColor: .woodDark)),
        .init(id: "Intern", role: "Intern", look: Look(shirt: .window, hair: .spiky, hairColor: .wood)),
    ]

    static func named(_ id: String) -> Employee { roster.first { $0.id == id }! }
}

/// Where someone sits and what the engine says they're doing right now.
struct Seat: Sendable {
    let who: String
    let x: Int, y: Int
    let pose: Pose
    var bubble: Sprites.Bubble? = nil
    var lamp = false
}

struct OfficeSpec: Sendable {
    let name: String
    let caption: String
    let charHeight: Int
    let widthTiles: Int, heightTiles: Int
    let seats: [Seat]
    var night = false
    var meetingArea = true
    var tileScale = 2
}

enum OfficeBuilder {
    /// Returns the room, the status bubbles (a separate layer: palette swaps never dim a signal) and the lamp pools.
    static func scene(_ spec: OfficeSpec) -> (Sprite, Sprite, [(x: Int, y: Int, r: Int)]) {
        var s = Sprite(width: spec.widthTiles * 16, height: spec.heightTiles * 16)
        var signals = Sprite(width: s.width, height: s.height)
        let wallRows = 3
        for ty in 0..<spec.heightTiles {
            for tx in 0..<spec.widthTiles {
                s.stamp(ty < wallRows ? Sprites.wallTile(bottom: ty == wallRows - 1) : Sprites.floorTile(tx * 7 + ty * 3), at: tx * 16, ty * 16)
            }
        }
        let w = s.width
        // The window is the one light source by day, top left.
        for i in 0..<3 { s.stamp(Sprites.window(), at: 18 + i * 44, 10) }
        s.stamp(Sprites.bookshelf(), at: w - 34, 20)
        s.stamp(Sprites.coffeeMachine(), at: w - 52, 38)
        s.stamp(Sprites.plant(), at: 2, 38)
        s.stamp(Sprites.plant(), at: w - 16, s.height - 12)
        if spec.meetingArea {
            s.stamp(Sprites.rug(width: 96, height: 56), at: w - 120, s.height - 84)
            s.stamp(Sprites.meetingTable(), at: w - 96, s.height - 70)
        }

        var pools: [(x: Int, y: Int, r: Int)] = []
        // Paint back to front so lower desks overlap the row behind.
        for seat in spec.seats.sorted(by: { $0.y < $1.y }) {
            let e = Employee.named(seat.who)
            let ch = spec.charHeight
            let charY = seat.y - (ch == 32 ? 17 : 14)
            s.stamp(Sprites.character(e.look, pose: seat.pose, height: ch), at: seat.x + 2, charY)
            s.stamp(Sprites.desk(), at: seat.x, seat.y)
            if seat.lamp {
                s.stamp(Sprites.lampOnDesk(), at: seat.x + 1, seat.y)
                pools.append((x: seat.x + 12, y: seat.y + 4, r: 20))
            }
            if let b = seat.bubble {
                let bubble = Sprites.bubble(b)
                signals.stamp(bubble, at: seat.x + 10 - bubble.width / 2 + 2, charY - bubble.height - 1)
            }
        }
        return (s, signals, pools)
    }
}

/// One office sample with its caption, as shown at gate 1.
struct OfficeSampleView: View {
    @Environment(\.theme) private var t
    let spec: OfficeSpec

    var body: some View {
        let (sprite, signals, pools) = OfficeBuilder.scene(spec)
        VStack(alignment: .leading, spacing: Space.sm) {
            ZStack {
                PixelCanvas(sprite: sprite, scale: spec.tileScale, nightPools: spec.night ? pools : nil)
                PixelCanvas(sprite: signals, scale: spec.tileScale)
            }
            Text(spec.name).font(HQFont.section).foregroundStyle(t.text)
            Text(spec.caption).font(HQFont.body).foregroundStyle(t.muted)
                .frame(width: CGFloat(sprite.width * spec.tileScale), alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.lg)
        .background(t.surface)
    }
}

enum ArtDirection {
    /// A: pods of desks, 16×24 characters, meeting rug. The current DESIGN.md default.
    static let a = OfficeSpec(
        name: "A · Studio pods, 16×24 characters (recommended)",
        caption: "Ten desks in pods beside a meeting rug. Short figures keep the 32×20 map readable at 2× and fit everyone on one screen. Shown: Dev 2 waiting for you (!), QA stuck (red cloud), Researcher asleep on a limit (zzz), Intern on an unknown event (?).",
        charHeight: 24, widthTiles: 24, heightTiles: 13,
        seats: [
            Seat(who: "Product", x: 20, y: 66, pose: .reading),
            Seat(who: "Tech lead", x: 68, y: 66, pose: .typing),
            Seat(who: "CEO", x: 196, y: 66, pose: .idle),
            Seat(who: "Dev", x: 20, y: 114, pose: .typing),
            Seat(who: "Dev 2", x: 68, y: 114, pose: .idle, bubble: .needsYou),
            Seat(who: "Designer", x: 124, y: 114, pose: .reading),
            Seat(who: "QA", x: 20, y: 162, pose: .stuck, bubble: .cloud),
            Seat(who: "Researcher", x: 68, y: 162, pose: .sleeping, bubble: .zzz),
            Seat(who: "Writer", x: 124, y: 162, pose: .typing),
            Seat(who: "Intern", x: 172, y: 162, pose: .idle, bubble: .unknown),
        ]
    )

    /// B: two long rows facing you, 16×32 characters. More room per pose, fewer desks per screen.
    static let b = OfficeSpec(
        name: "B · Open rows, 16×32 characters",
        caption: "Two rows of five desks facing you. Taller figures give faces and poses more pixels (hands on head, the paper when reading), but each row needs 2 tiles more, so the 32×20 map holds fewer rooms.",
        charHeight: 32, widthTiles: 24, heightTiles: 13, seats: [
            Seat(who: "CEO", x: 16, y: 80, pose: .idle),
            Seat(who: "Product", x: 64, y: 80, pose: .reading),
            Seat(who: "Tech lead", x: 112, y: 80, pose: .typing),
            Seat(who: "Dev", x: 160, y: 80, pose: .typing),
            Seat(who: "Dev 2", x: 208, y: 80, pose: .idle, bubble: .needsYou),
            Seat(who: "Designer", x: 16, y: 160, pose: .reading),
            Seat(who: "QA", x: 64, y: 160, pose: .stuck, bubble: .cloud),
            Seat(who: "Researcher", x: 112, y: 160, pose: .sleeping, bubble: .zzz),
            Seat(who: "Writer", x: 160, y: 160, pose: .typing),
            Seat(who: "Intern", x: 208, y: 160, pose: .wave),
        ],
        meetingArea: true
    )

    /// C: layout A at night. A palette swap, with lamp pools only where someone is really working.
    static let c = OfficeSpec(
        name: "C · Night shift (layout A, night palette)",
        caption: "The same office after dark: the night palette is swapped in, and desk lamps light only the people the engine says are working. Dev types under a lamp, Dev 2 waits for you, and everyone else is idle or asleep. This is the night state of A, not a separate style.",
        charHeight: 24, widthTiles: 24, heightTiles: 13,
        seats: [
            Seat(who: "Product", x: 20, y: 66, pose: .idle),
            Seat(who: "Tech lead", x: 68, y: 66, pose: .sleeping, bubble: .zzz),
            Seat(who: "CEO", x: 196, y: 66, pose: .idle),
            Seat(who: "Dev", x: 20, y: 114, pose: .typing, lamp: true),
            Seat(who: "Dev 2", x: 68, y: 114, pose: .idle, bubble: .needsYou, lamp: true),
            Seat(who: "Designer", x: 124, y: 114, pose: .idle),
            Seat(who: "QA", x: 20, y: 162, pose: .reading, lamp: true),
            Seat(who: "Researcher", x: 68, y: 162, pose: .sleeping, bubble: .zzz),
            Seat(who: "Writer", x: 124, y: 162, pose: .idle),
            Seat(who: "Intern", x: 172, y: 162, pose: .sleeping, bubble: .zzz),
        ],
        night: true
    )
}

/// Every pose at 4× for both heights, plus the silhouette test (ink only) from DESIGN.md.
struct SpriteSheetView: View {
    @Environment(\.theme) private var t
    let poses: [(Pose, String)] = [(.idle, "Idle"), (.typing, "Typing"), (.reading, "Reading"),
                                   (.stuck, "Stuck"), (.sleeping, "Asleep"), (.wave, "Done (wave)")]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("Poses at 4×: 16×24 against 16×32").font(HQFont.section).foregroundStyle(t.text)
            ForEach([24, 32], id: \.self) { h in
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("16×\(h)").font(HQFont.headline).foregroundStyle(t.text)
                    HStack(alignment: .bottom, spacing: Space.lg) {
                        ForEach(Array(poses.enumerated()), id: \.offset) { i, p in
                            let e = Employee.roster[(i + 3) % Employee.roster.count]
                            VStack(spacing: Space.xs) {
                                PixelCanvas(sprite: Sprites.character(e.look, pose: p.0, height: h), scale: 4)
                                PixelCanvas(sprite: silhouette(Sprites.character(e.look, pose: p.0, height: h)), scale: 2)
                                Text(p.1).font(HQFont.label).foregroundStyle(t.muted)
                            }
                        }
                    }
                }
            }
            Text("Second row in each set: the silhouette test. The state should read from the ink shape alone.")
                .font(HQFont.body).foregroundStyle(t.muted)
        }
        .padding(Space.lg)
        .background(t.surface)
    }

    private func silhouette(_ s: Sprite) -> Sprite {
        var out = s
        out.pixels = s.pixels.map { $0 == nil ? nil : .ink }
        return out
    }
}

/// The ten employees side by side: one shirt colour plus a hair shape each.
struct RosterLineupView: View {
    @Environment(\.theme) private var t
    var height = 24
    var body: some View {
        HStack(alignment: .bottom, spacing: Space.md) {
            ForEach(Employee.roster) { e in
                VStack(spacing: Space.xs) {
                    PixelCanvas(sprite: Sprites.character(e.look, pose: .idle, height: height), scale: 3)
                    Text(e.id).font(HQFont.label).foregroundStyle(t.muted)
                }
            }
        }
        .padding(Space.lg)
        .background(t.surface)
    }
}

#Preview("A · Studio pods 16×24") { Themed { OfficeSampleView(spec: ArtDirection.a) } }
#Preview("B · Open rows 16×32") { Themed { OfficeSampleView(spec: ArtDirection.b) } }
#Preview("C · Night shift") { Themed { OfficeSampleView(spec: ArtDirection.c) } }
#Preview("Sprite sheet") { Themed { SpriteSheetView() } }
#Preview("Roster") { Themed { RosterLineupView() } }
