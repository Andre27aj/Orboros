// swift-tools-version:6.0
import PackageDescription
let package = Package(
    name: "Orboros",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "OrborosCore"),
        .executableTarget(name: "Orboros", dependencies: ["OrborosCore"]),
        .executableTarget(name: "essai", dependencies: ["OrborosCore"]),
        .testTarget(name: "OrborosCoreTests", dependencies: ["OrborosCore"]),
    ],
    swiftLanguageModes: [.v5]
)
