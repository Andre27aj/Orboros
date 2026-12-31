// swift-tools-version:6.0
import PackageDescription
let package = Package(
    name: "Regie",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "RegieCore"),
        .executableTarget(name: "Regie", dependencies: ["RegieCore"]),
        .executableTarget(name: "essai", dependencies: ["RegieCore"]),
        .testTarget(name: "RegieCoreTests", dependencies: ["RegieCore"]),
    ],
    swiftLanguageModes: [.v5]
)
