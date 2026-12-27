import AppKit
import Foundation

/// A screen on a stand in the hub, or in the meeting room: one large number to read from afar, the rows close up.
public struct Board: Hashable, Sendable {
    public var number: String
    public var caption: String
    public var rows: [String]
    public init(number: String, caption: String, rows: [String] = []) {
        self.number = number
        self.caption = caption
        self.rows = rows
    }
}

/// The small pictures on screens and faces, drawn in code.
enum Pictures {
    enum Work: String, CaseIterable { case code, terminal, doc, chart, error }

    static func draw(_ wide: Int, _ high: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        body(context)
        return context.makeImage()
    }

    private static func fill(_ context: CGContext, _ hex: String, _ box: CGRect, round: CGFloat = 0) {
        context.setFillColor(.hex(hex))
        context.addPath(CGPath(roundedRect: box, cornerWidth: round, cornerHeight: round, transform: nil))
        context.fillPath()
    }

    /// A monitor's picture. `step` 0 to 3 fills in more lines, so that work shows as lines arriving.
    static func work(_ kind: Work, _ step: Int) -> CGImage? {
        draw(256, 148) { context in
            let dark = kind == .code || kind == .terminal || kind == .error
            fill(context, dark ? "1D2126" : "F1EEE6", CGRect(x: 0, y: 0, width: 256, height: 148))
            let lines = [150, 96, 176, 120, 60, 168, 132, 88, 150]
            if kind == .chart {
                for (index, tall) in [34, 58, 46, 80, 66, 98].enumerated() {
                    let high = CGFloat(tall) * (index < 3 + step ? 1 : 0.35)
                    fill(
                        context, index == 3 ? "C8962E" : "3C8983",
                        CGRect(x: 24 + index * 36, y: 18, width: 24, height: Int(high)))
                }
                return
            }
            for (index, long) in lines.prefix(5 + step).enumerated() {
                let inset = kind == .code ? [0, 14, 28, 28, 14][index % 5] : 0
                let colour =
                    switch kind {
                    case .code: ["7FA9D1", "D8B26A", "C9C4BA", "9BBF8F"][index % 4]
                    case .terminal: index % 3 == 2 ? "C9C4BA" : "9BBF8F"
                    case .error: index > 2 ? "EE8172" : "C9C4BA"
                    default: index == 0 ? "33415C" : "A9A498"
                    }
                fill(
                    context, colour,
                    CGRect(x: 18 + inset, y: 124 - index * 14, width: long, height: index == 0 && !dark ? 9 : 6),
                    round: 2)
            }
        }
    }

    /// A robot's face: 0.226 x 0.108 m of screen.
    static func face(_ face: Robot.Face) -> CGImage? {
        draw(268, 128) { context in
            let box = CGRect(x: 0, y: 0, width: 268, height: 128)
            fill(context, face == .ask ? "FFAE2E" : "17191B", box)
            let eyes = [CGPoint(x: 69, y: 64), CGPoint(x: 199, y: 64)]
            context.setLineCap(.round)
            context.setLineWidth(15)
            for eye in eyes where face != .ask && face != .dark && face != .unknown {
                switch face {
                case .stuck:
                    context.setStrokeColor(.hex("F0523E"))
                    for sign in [-1.0, 1] {
                        context.move(to: CGPoint(x: eye.x - 26, y: eye.y - 26 * sign))
                        context.addLine(to: CGPoint(x: eye.x + 26, y: eye.y + 26 * sign))
                    }
                    context.strokePath()
                case .happy:
                    context.setStrokeColor(.hex("F6F1DC"))
                    context.addArc(
                        center: CGPoint(x: eye.x, y: eye.y - 12), radius: 27, startAngle: 0.25, endAngle: .pi - 0.25,
                        clockwise: false)
                    context.strokePath()
                case .asleep:
                    fill(context, "6F8FB8", CGRect(x: eye.x - 30, y: eye.y - 20, width: 60, height: 13), round: 6)
                case .blink:
                    fill(context, "F6F1DC", CGRect(x: eye.x - 26, y: eye.y + 14, width: 52, height: 12), round: 6)
                default:
                    fill(
                        context, "F6F1DC",
                        CGRect(x: eye.x - 26, y: eye.y - 26 + (face == .thinking ? 20 : 0), width: 52, height: 52),
                        round: 26)
                }
            }
            if face == .ask { write("!", 108, "2A1D05", CGPoint(x: 134, y: 24), context, middle: true) }
            if face == .unknown { write("?", 96, "F6F1DC", CGPoint(x: 134, y: 28), context, middle: true) }
        }
    }

    static func write(
        _ text: String, _ size: CGFloat, _ hex: String, _ spot: CGPoint, _ context: CGContext, middle: Bool = false
    ) {
        let font = NSFont.systemFont(ofSize: size, weight: size > 60 ? .bold : .medium)
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(
                string: text, attributes: [.font: font, .foregroundColor: NSColor(cgColor: .hex(hex)) ?? .black]))
        let wide = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textPosition = CGPoint(x: spot.x - (middle ? wide / 2 : 0), y: spot.y)
        CTLineDraw(line, context)
    }

    static func board(_ board: Board) -> CGImage? {
        draw(1024, 604) { context in
            fill(context, "F4F1E9", CGRect(x: 0, y: 0, width: 1024, height: 604))
            write(board.number, board.number.count > 6 ? 120 : 190, "26282A", CGPoint(x: 56, y: 330), context)
            write(board.caption, 40, "5B5E62", CGPoint(x: 60, y: 262), context)
            for (index, row) in board.rows.prefix(4).enumerated() {
                let high = 190 - CGFloat(index) * 52
                fill(context, "D9D4C8", CGRect(x: 60, y: high + 40, width: 904, height: 2))
                let short = row.count > 46 ? row.prefix(45) + "…" : row[...]
                write(String(short), 32, "26282A", CGPoint(x: 60, y: high), context)
            }
        }
    }

    /// The LED wall's five panels: the Task board on three of them, with Activity in the middle and Usage at the end.
    static func wall(_ boards: [Board]) -> [CGImage?] {
        guard boards.count == 3 else { return boards.map { panel($0, $0.rows) } }
        let tasks = boards[0], first = 9, more = 14
        func rows(_ from: Int, _ count: Int) -> [String] { Array(tasks.rows.dropFirst(from).prefix(count)) }
        return [
            panel(tasks, rows(0, first)), panel(nil, rows(first, more)), panel(boards[1], boards[1].rows),
            panel(nil, rows(first + more, more)), panel(boards[2], boards[2].rows),
        ]
    }

    /// The karaoke booth's screen, waiting for a song.
    static func karaoke() -> CGImage? {
        draw(1024, 604) { context in
            fill(context, "3B2433", CGRect(x: 0, y: 0, width: 1024, height: 604))
            write("Pick a song", 96, "F6E3C8", CGPoint(x: 512, y: 300), context, middle: true)
            for (index, colour) in ["E08A5B", "D9B24C", "7FA68A", "6F8FB8"].enumerated() {
                fill(context, colour, CGRect(x: 212 + index * 160, y: 170, width: 120, height: 14), round: 7)
            }
        }
    }

    /// 1.56 x 2.38 m.
    private static func panel(_ board: Board?, _ rows: [String]) -> CGImage? {
        draw(780, 1190) { context in
            fill(context, "F4F1E9", CGRect(x: 0, y: 0, width: 780, height: 1190))
            var high = 1100.0
            if let board {
                write(board.number, board.number.count > 6 ? 90 : 170, "26282A", CGPoint(x: 48, y: 990), context)
                write(board.caption, 38, "5B5E62", CGPoint(x: 52, y: 920), context)
                high = 830
            }
            for row in rows where high > 40 {
                fill(context, "D9D4C8", CGRect(x: 52, y: high + 48, width: 676, height: 2))
                write(row.count > 36 ? row.prefix(35) + "…" : row, 34, "26282A", CGPoint(x: 52, y: high), context)
                high -= 76
            }
        }
    }

    /// The meeting room's screen: the open decision, in full sentences.
    static func decision(_ text: String) -> CGImage? {
        draw(1024, 568) { context in
            fill(context, "F4F1E9", CGRect(x: 0, y: 0, width: 1024, height: 568))
            write("To decide", 38, "8A5A12", CGPoint(x: 56, y: 490), context)
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 8
            let words = NSAttributedString(
                string: String(text.prefix(260)),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 44, weight: .medium), .paragraphStyle: style,
                    .foregroundColor: NSColor(cgColor: .hex("26282A")) ?? .black,
                ])
            let frame = CTFramesetterCreateFrame(
                CTFramesetterCreateWithAttributedString(words), CFRange(),
                CGPath(rect: CGRect(x: 56, y: 40, width: 912, height: 420), transform: nil), nil)
            CTFrameDraw(frame, context)
        }
    }

    /// A framed card on the Shipped wall: the goal's name and its date.
    static func card(_ title: String, _ date: String) -> CGImage? {
        draw(500, 400) { context in
            fill(context, "FBF8EF", CGRect(x: 0, y: 0, width: 500, height: 400))
            let words = NSAttributedString(
                string: String(title.prefix(60)),
                attributes: [
                    .font: NSFont.systemFont(ofSize: 52, weight: .semibold),
                    .foregroundColor: NSColor(cgColor: .hex("26282A")) ?? .black,
                ])
            let frame = CTFramesetterCreateFrame(
                CTFramesetterCreateWithAttributedString(words), CFRange(),
                CGPath(rect: CGRect(x: 36, y: 110, width: 428, height: 250), transform: nil), nil)
            CTFrameDraw(frame, context)
            write(date, 38, "5B5E62", CGPoint(x: 38, y: 48), context)
        }
    }
}
