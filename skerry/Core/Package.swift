// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SkerryCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "SkerryCore", targets: ["SkerryModel", "SkerrySources", "SkerryStore", "SkerryTransfer", "SkerryLogic"])
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .systemLibrary(name: "CZlib"),
        .target(name: "SkerryModel"),
        .target(name: "SkerrySources", dependencies: ["SkerryModel"]),
        .target(name: "SkerryStore", dependencies: ["SkerryModel", "CSQLite"]),
        .target(name: "SkerryTransfer", dependencies: ["SkerryModel", "CSQLite", "CZlib"]),
        .target(name: "SkerryLogic", dependencies: ["SkerryModel"]),
        .testTarget(name: "SkerryModelTests", dependencies: ["SkerryModel"]),
        .testTarget(name: "SkerrySourcesTests", dependencies: ["SkerrySources"]),
        .testTarget(name: "SkerryStoreTests", dependencies: ["SkerryStore"]),
        .testTarget(name: "SkerryTransferTests", dependencies: ["SkerryTransfer"]),
        .testTarget(name: "SkerryLogicTests", dependencies: ["SkerryLogic"]),
        // Talks to the real services, and only when SKERRY_LIVE=1. See Tests/SkerryLiveTests/Live.swift.
        .testTarget(name: "SkerryLiveTests", dependencies: ["SkerrySources"]),
    ]
)
