import AppKit
import CoreGraphics
import Foundation
import HQBuilding
import Testing

@testable import HQScene

/// The faces beside the names in the Inbox, the inspector, meetings and on the watch wall.
@MainActor @Suite(.serialized) struct PortraitTests {
    /// How many different colours a picture has, coarsely: a face has many, an empty backdrop one.
    private func colours(_ image: CGImage) -> Int {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return 0 }
        return Set(
            (0..<image.width * image.height).map { index in
                (0..<3).reduce(0) { $0 << 4 | Int(bytes[index * 4 + $1] >> 4) }
            }
        ).count
    }

    @Test func everyoneHasAFaceOfTheirOwn() async throws {
        let stage = await Stage(.opening(), await Shared.pieces())
        let portraits = try Portraits(stage, try #require(MTLCreateSystemDefaultDevice()))
        let side = Portraits.side, wide = 12
        var seen: Set<Data> = []
        let everyone = Roster.all.flatMap { role in Look.allCases.map { Worker(role: role.role, look: $0) } }
        let sheet = try #require(
            Pictures.draw(side * wide, side * ((everyone.count + wide - 1) / wide)) { _ in })
        let context = try #require(
            CGContext(
                data: nil, width: sheet.width, height: sheet.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for (index, worker) in everyone.enumerated() {
            let picture = try #require(try await portraits.draw(worker))
            #expect(colours(picture) > 24, "\(worker.role) as a \(worker.look) can be seen")
            if let data = picture.dataProvider?.data { seen.insert(data as Data) }
            context.draw(
                picture, in: CGRect(x: index % wide * side, y: index / wide * side, width: side, height: side))
        }
        #expect(seen.count > everyone.count * 2 / 3, "copies of one picture would mean the renderer kept the last one")
        let folder = FileManager.default.temporaryDirectory.appending(path: "hq-snapshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let image = try #require(context.makeImage())
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: folder.appending(path: "portraits.png"))
    }
}
