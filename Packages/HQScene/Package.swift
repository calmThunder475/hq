// swift-tools-version: 6.0
// HQScene: the 3D office, drawn with RealityKit from HQBuilding's numbers. No engine types and no panels: the app hands
// it an `OfficeScene` and puts its own badges on top. `office-shot` renders pictures and measures speed without a window.
import PackageDescription

let package = Package(
    name: "HQScene",
    platforms: [.macOS("26.0")],
    products: [.library(name: "HQScene", targets: ["HQScene"])],
    dependencies: [.package(path: "../HQEngine")],
    targets: [
        // Optimised in Debug too: it reads every triangle of the hall, which takes minutes otherwise.
        .target(
            name: "HQScene", dependencies: [.product(name: "HQBuilding", package: "HQEngine")],
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .executableTarget(
            name: "office-shot", dependencies: ["HQScene", .product(name: "HQBuilding", package: "HQEngine")]),
        .testTarget(
            name: "HQSceneTests", dependencies: ["HQScene", .product(name: "HQBuilding", package: "HQEngine")]),
    ]
)
