// Renders every preview to PNG so the gate 1 samples are the code's own output.
// Build and run: scripts in Design/Previews/README.md. Not part of the app target.
import SwiftUI
import HQPreviews

@MainActor
func save<V: View>(_ name: String, dark: Bool = false, _ view: V, to dir: URL) {
    let content = Themed { view }.environment(\.colorScheme, dark ? .dark : .light)
    let r = ImageRenderer(content: content)
    r.scale = 2
    guard let img = r.nsImage, let tiff = img.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
        print("FAILED \(name)"); return
    }
    let url = dir.appendingPathComponent("\(name)\(dark ? "-dark" : "").png")
    try? png.write(to: url)
    print("SAVED \(url.path) \(Int(img.size.width))x\(Int(img.size.height))")
}

@main
struct Render {
    @MainActor static func main() {
        let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (name, view) in Gallery.all {
            save(name, view, to: dir)
            if Gallery.alsoDark.contains(name) { save(name, dark: true, view, to: dir) }
        }
    }
}
