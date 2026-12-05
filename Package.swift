// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HermesCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "HermesCore", targets: ["HermesCore"]),
        .executable(name: "hermes-next", targets: ["HermesNext"]),
        .executable(name: "hermes-week", targets: ["HermesWeek"])
    ],
    targets: [
        .target(name: "HermesCore", resources: [.process("Resources")]),
        .executableTarget(name: "HermesNext", dependencies: ["HermesCore"]),
        .executableTarget(name: "HermesWeek", dependencies: ["HermesCore"]),
        .testTarget(name: "HermesCoreTests", dependencies: ["HermesCore"])
    ]
)
