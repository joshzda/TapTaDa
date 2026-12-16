// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "TapTaDa",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "TapTaDa", targets: ["TapTaDa"])],
    targets: [
        .target(name: "TapTaDaCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "TapTaDa", dependencies: ["TapTaDaCore"]),
        .testTarget(name: "TapTaDaTests", dependencies: ["TapTaDaCore", "TapTaDa"])
    ]
)
