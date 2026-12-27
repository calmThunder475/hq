// swift-tools-version: 6.0
// M0 design previews for HQ. Open this folder in Xcode to see every #Preview, or run
// `swift run hq-render <dir>` to write them all out as PNGs. Not shipped; M1 moves the tokens into the app.
import PackageDescription

let package = Package(
    name: "HQPreviews",
    platforms: [.macOS(.v15)],
    products: [.library(name: "HQPreviews", targets: ["HQPreviews"])],
    targets: [
        .target(name: "HQPreviews"),
        .executableTarget(name: "hq-render", dependencies: ["HQPreviews"]),
    ]
)
