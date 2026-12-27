// swift-tools-version: 6.0
// HQEngine: the engine, with no UI. Modules are listed in docs/plan.md ("Architecture at a glance").
// HQTestSupport is linked only by test and preview targets; the app's release build must never link it.
import PackageDescription

let package = Package(
    name: "HQEngine",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HQModel", targets: ["HQModel"]),
        .library(name: "HQBuilding", targets: ["HQBuilding"]),
        .library(name: "HQTestSupport", targets: ["HQTestSupport"]),
        .library(name: "HQStore", targets: ["HQStore"]),
        .library(name: "HQGit", targets: ["HQGit"]),
        .library(name: "HQAdapters", targets: ["HQAdapters"]),
        .library(name: "HQApprovals", targets: ["HQApprovals"]),
        .library(name: "HQHookKit", targets: ["HQHookKit"]),
        .library(name: "HQListener", targets: ["HQListener"]),
        .library(name: "HQCanary", targets: ["HQCanary"]),
        .library(name: "HQOrchestrator", targets: ["HQOrchestrator"]),
        .library(name: "HQCompany", targets: ["HQCompany"]),
        .library(name: "HQRuntime", targets: ["HQRuntime"]),
    ],
    dependencies: [
        // MIT; listed in LICENSES.md. Pinned exactly so builds don't change under us.
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1")
    ],
    targets: [
        .target(name: "HQModel"),
        // The office as numbers: floor plan, growth, desks, paths, and who does what where. No UI, no engine types.
        .target(name: "HQBuilding"),
        .testTarget(name: "HQBuildingTests", dependencies: ["HQBuilding"]),
        // Test and preview builds only (the DecisionInjector replays owner decisions); the app never links it.
        .target(
            name: "HQTestSupport",
            dependencies: [
                "HQModel", "HQAdapters", "HQGit", "HQOrchestrator", "HQStore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]),
        .target(name: "HQStore", dependencies: ["HQModel", .product(name: "GRDB", package: "GRDB.swift")]),
        .target(name: "HQGit", dependencies: ["HQModel"]),
        .target(name: "HQAdapters", dependencies: ["HQModel", "HQGit"], resources: [.copy("Scenarios")]),
        // Every allow/deny decision: the Bash classifier, path scope, grants and the DecisionEngine (plan, M3).
        .target(
            name: "HQApprovals",
            dependencies: ["HQModel", "HQStore", .product(name: "GRDB", package: "GRDB.swift")]),
        // hq-hook's code (wire format, client, the deny-on-every-error main); Foundation only, so the helper the
        // app embeds stays small. hq-hook-dev is its package build, for tests that spawn the real client.
        .target(name: "HQHookKit"),
        .executableTarget(name: "hq-hook-dev", dependencies: ["HQHookKit"]),
        .target(name: "HQListener", dependencies: ["HQHookKit", "HQAdapters", "HQApprovals", "HQModel"]),
        .target(name: "HQCanary", dependencies: ["HQListener", "HQAdapters", "HQGit", "HQModel"]),
        .executableTarget(name: "hq-canary", dependencies: ["HQCanary", "HQAdapters", "HQModel", "hq-hook-dev"]),
        .testTarget(
            name: "HQCanaryTests", dependencies: ["HQCanary", "HQAdapters", "HQModel", "hq-hook-dev"]),
        .testTarget(
            name: "HQListenerTests",
            dependencies: ["HQListener", "HQHookKit", "HQAdapters", "HQApprovals", "HQModel", "hq-hook-dev"]),
        .testTarget(
            name: "HQApprovalsTests", dependencies: ["HQApprovals", "HQModel", "HQStore", "HQTestSupport"],
            resources: [.copy("Resources")]),
        .target(
            name: "HQOrchestrator",
            dependencies: [
                "HQModel", "HQStore", "HQGit", "HQAdapters", "HQApprovals",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]),
        // Who works here: the staff, its minimum and limits, hiring by workload. No CLI, no UI.
        .target(
            name: "HQCompany",
            dependencies: ["HQModel", "HQStore", .product(name: "GRDB", package: "GRDB.swift")]),
        .testTarget(
            name: "HQCompanyTests",
            dependencies: [
                "HQCompany", "HQModel", "HQStore", "HQTestSupport", .product(name: "GRDB", package: "GRDB.swift"),
            ]),
        // The app's composition root: readiness, banners and (step 6) the running office. No UI.
        .target(
            name: "HQRuntime",
            dependencies: [
                "HQModel", "HQStore", "HQGit", "HQAdapters", "HQListener", "HQCanary", "HQOrchestrator", "HQBuilding",
                "HQCompany", .product(name: "GRDB", package: "GRDB.swift"),
            ]),
        .testTarget(
            name: "HQRuntimeTests",
            dependencies: [
                "HQRuntime", "HQCanary", "HQModel", "HQStore", "HQGit", "HQAdapters", "HQOrchestrator", "HQHookKit",
                "HQBuilding",
                "HQTestSupport",
                "hq-hook-dev", .product(name: "GRDB", package: "GRDB.swift"),
            ]),
        .testTarget(name: "HQModelTests", dependencies: ["HQModel", "HQTestSupport"]),
        .testTarget(name: "HQStoreTests", dependencies: ["HQStore", "HQModel", "HQTestSupport"]),
        .testTarget(name: "HQGitTests", dependencies: ["HQGit", "HQModel"]),
        .testTarget(name: "HQAdaptersTests", dependencies: ["HQAdapters", "HQGit", "HQModel", "HQTestSupport"]),
        .executableTarget(
            name: "hq-eval", dependencies: ["HQRuntime", "HQModel", "hq-hook-dev"]),
        .executableTarget(
            name: "hq-engine-testhost",
            dependencies: [
                "HQRuntime", "HQOrchestrator", "HQAdapters", "HQGit", "HQModel", "HQStore", "HQTestSupport",
            ]),
        .testTarget(
            name: "HQOrchestratorTests",
            dependencies: [
                "HQOrchestrator", "HQAdapters", "HQGit", "HQModel", "HQStore", "HQTestSupport", "hq-engine-testhost",
                .product(name: "GRDB", package: "GRDB.swift"),
            ]),
    ]
)
