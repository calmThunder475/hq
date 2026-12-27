// Finishes the samples: draws the badge overlay in the app's own style, and puts a direction next to the references.
// swift overlay.swift badges in.png in.json out.jpg      the overview with department badges and status marks
// swift overlay.swift plain  in.png out.jpg              just a JPEG
// swift overlay.swift lineup in.png in.json out.jpg      the 32 roles with their names, and a mark under the default look
// swift overlay.swift sheet  out.jpg title ref1 ref2 picture...   references on top, the direction's pictures below
import AppKit

let args = Array(CommandLine.arguments.dropFirst())

func stop(_ why: String) -> Never {
    print(why)
    exit(1)
}

func load(_ path: String) -> CGImage {
    guard let data = FileManager.default.contents(atPath: path), let image = NSBitmapImageRep(data: data)?.cgImage
    else { stop("Can't read \(path)") }
    return image
}

/// Draws a picture where it belongs on the canvas in use.
func place(_ image: CGImage, _ rect: CGRect) { NSGraphicsContext.current?.cgContext.draw(image, in: rect) }

func canvas(_ wide: Int, _ high: Int, _ draw: (CGFloat, CGFloat) -> Void) -> NSBitmapImageRep {
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: wide, pixelsHigh: high, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    else { stop("Can't make a canvas") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(CGFloat(wide), CGFloat(high))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func save(_ rep: NSBitmapImageRep, _ path: String) {
    let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
    guard FileManager.default.createFile(atPath: path, contents: data) else { stop("Can't write \(path)") }
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255,
        alpha: alpha)
}

func text(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight, _ tint: NSColor) -> NSAttributedString {
    NSAttributedString(
        string: string,
        attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: tint])
}

func centred(_ words: NSAttributedString, _ x: CGFloat, _ y: CGFloat) {
    let size = words.size()
    words.draw(at: NSPoint(x: x - size.width / 2, y: y - size.height / 2))
}

func symbol(_ name: String, _ size: CGFloat, _ tint: NSColor, _ x: CGFloat, _ y: CGFloat) {
    let config = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold).applying(.init(paletteColors: [tint]))
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    else { return }
    image.draw(
        in: NSRect(
            x: x - image.size.width / 2, y: y - image.size.height / 2, width: image.size.width,
            height: image.size.height))
}

func plate(_ path: NSBezierPath, _ fill: NSColor) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x000000, 0.28)
    shadow.shadowBlurRadius = 7
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.set()
    fill.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    color(0x1E1A1D, 0.16).setStroke()
    path.lineWidth = 1.5
    path.stroke()
}

let looks: [String: (UInt32, String)] = [
    "Leadership": (0x33415C, "flag"), "Product": (0x5F8A5B, "checklist"), "Design": (0x82639E, "paintbrush.pointed"),
    "Engineering": (0x3F6C94, "chevron.left.forwardslash.chevron.right"), "Data": (0x3C8983, "chart.bar"),
    "Business": (0x85873F, "briefcase"), "Marketing & sales": (0xB2587A, "megaphone"),
    "People & admin": (0x86A2BA, "person.2"),
    // Round 4 has a badge per zone, by the names in floorplan.py
    "hub": (0x33415C, "flag"), "product": (0x5F8A5B, "checklist"), "design": (0x82639E, "paintbrush.pointed"),
    "build": (0x3F6C94, "chevron.left.forwardslash.chevron.right"), "quality": (0x3F6C94, "checkmark.shield"),
    "data": (0x3C8983, "chart.bar"), "business": (0x85873F, "briefcase"), "marketing": (0xB2587A, "megaphone"),
    "people": (0x86A2BA, "person.2"),
]

struct Spots: Decodable {
    /// `at` is x, y and the distance from the camera, as `shoot.py` writes them.
    struct Badge: Decodable {
        let name: String
        let spot: [Double]
        let working: Int
        let waiting: Int
        enum CodingKeys: String, CodingKey {
            case name, working, waiting
            case spot = "at"
        }
    }
    struct Mark: Decodable {
        let kind: String
        let spot: [Double]
        enum CodingKeys: String, CodingKey {
            case kind
            case spot = "at"
        }
    }
    let badges: [Badge]
    let marks: [Mark]
}

switch args.first {
case "badges":
    let image = load(args[1])
    guard let data = FileManager.default.contents(atPath: args[2]),
        let spots = try? JSONDecoder().decode(Spots.self, from: data)
    else { stop("Can't read \(args[2])") }
    save(
        canvas(image.width, image.height) { width, height in
            place(image, CGRect(x: 0, y: 0, width: width, height: height))
            for badge in spots.badges.sorted(by: { $0.spot[2] > $1.spot[2] }) {
                guard let (tint, icon) = looks[badge.name] else { continue }
                let radius: CGFloat = 31
                let x = badge.spot[0] * width - radius - 26
                let y = height - badge.spot[1] * height
                let hexagon = NSBezierPath()
                for corner in 0..<6 {
                    let angle = CGFloat(corner) * .pi / 3 + .pi / 6
                    let point = NSPoint(x: x + radius * cos(angle), y: y + radius * sin(angle))
                    if corner == 0 { hexagon.move(to: point) } else { hexagon.line(to: point) }
                }
                hexagon.close()
                hexagon.lineJoinStyle = .round
                plate(hexagon, color(0xFFFFFF))
                symbol(icon, 21, color(tint), x, y)
                let count = text("\(badge.working)", 18, .semibold, color(0x1E1A1D))
                let pill = NSRect(
                    x: x + radius * 0.62, y: y - radius * 1.02, width: max(28, count.size().width + 16), height: 27)
                plate(NSBezierPath(roundedRect: pill, xRadius: 13.5, yRadius: 13.5), color(0xFFFFFF))
                centred(count, pill.midX, pill.midY)
                if badge.waiting > 0 {
                    let dot = NSRect(x: x + radius * 0.55, y: y + radius * 0.32, width: 29, height: 29)
                    plate(NSBezierPath(ovalIn: dot), color(0xFFAE2E))
                    centred(text("\(badge.waiting)", 18, .bold, color(0x1E1A1D)), dot.midX, dot.midY)
                }
            }
            for mark in spots.marks {
                let x = mark.spot[0] * width
                let y = height - mark.spot[1] * height + 16
                let disc = NSBezierPath(ovalIn: NSRect(x: x - 16, y: y - 16, width: 32, height: 32))
                if mark.kind == "waiting" {
                    plate(disc, color(0xFFAE2E))
                    centred(text("!", 23, .heavy, color(0x1E1A1D)), x, y)
                } else {
                    plate(disc, color(0xFFFFFF))
                    symbol("cloud.fill", 16, color(0xF0523E), x, y)
                }
            }
        }, args[3])
case "lineup":
    struct Role: Decodable {
        let name: String
        let `default`: String
        let spots: [[Double]]
    }
    let image = load(args[1])
    guard let data = FileManager.default.contents(atPath: args[2]),
        let roles = try? JSONDecoder().decode([Role].self, from: data)
    else { stop("Can't read \(args[2])") }
    save(
        canvas(image.width, image.height) { width, height in
            place(image, CGRect(x: 0, y: 0, width: width, height: height))
            let size = width / 92
            for role in roles {
                let x = role.spots[0][0] * width, y = height - role.spots[0][1] * height - size * 2.05
                centred(text(role.name, size * 1.12, .semibold, color(0x1E1A1D)), x, y)
                for (index, look) in ["human", "toolbot"].enumerated() where look == role.default {
                    let middle = role.spots[index + 1][0] * width
                    let words = text("Default", size * 0.8, .semibold, color(0xFFFFFF))
                    let wide = words.size().width + size
                    let pill = NSRect(x: middle - wide / 2, y: y + size * 0.67, width: wide, height: size * 1.25)
                    color(0x3F7A47).setFill()
                    NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
                    centred(words, pill.midX, pill.midY)
                }
            }
        }, args[3])
case "plain":
    let image = load(args[1])
    save(NSBitmapImageRep(cgImage: image), args[2])
case "sheet":
    let refs = [load(args[3]), load(args[4])], shots = args.dropFirst(5).map(load)
    let width: CGFloat = 2400, gap: CGFloat = 24, margin: CGFloat = 40, inner = width - 2 * margin
    func high(_ row: [CGImage]) -> CGFloat {
        (inner - gap * CGFloat(row.count - 1)) / row.map { CGFloat($0.width) / CGFloat($0.height) }.reduce(0, +)
    }
    // The first row is the walk-in picture between the two references; the rest follow two by two
    var rows = [[refs[0], shots[0], refs[1]]]
    for first in stride(from: 1, to: shots.count, by: 2) {
        rows.append(Array(shots[first..<min(first + 2, shots.count)]))
    }
    let label: CGFloat = 44
    let total = margin * 2 + 70 + label + rows.map { high($0) + gap }.reduce(0, +)
    save(
        canvas(Int(width), Int(total)) { wide, tall in
            color(0xF6F4F0).setFill()
            NSRect(x: 0, y: 0, width: wide, height: tall).fill()
            var y = tall - margin - 48
            text(args[2], 40, .semibold, color(0x1E1A1D)).draw(at: NSPoint(x: margin, y: y))
            y -= 22
            for (number, row) in rows.enumerated() {
                let tall = high(row)
                if number == 0 { y -= label }
                var x = margin
                for (column, image) in row.enumerated() {
                    let wide = tall * CGFloat(image.width) / CGFloat(image.height)
                    place(image, CGRect(x: x, y: y - tall, width: wide, height: tall))
                    if number == 0 {
                        text(
                            ["Reference: warehouse-1", "This direction, walk-in", "Reference: warehouse-2"][column], 24,
                            .medium, color(0x6E6660)
                        )
                        .draw(at: NSPoint(x: x, y: y + 8))
                    }
                    x += wide + gap
                }
                y -= tall + gap
            }
        }, args[1])
default:
    print("badges | lineup | plain | sheet")
    exit(2)
}
