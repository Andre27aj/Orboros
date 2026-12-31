// swift-tools-version:6.0
import PackageDescription
let package = Package(
    name: "Equipe",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "EquipeCore"),
        .executableTarget(name: "Equipe", dependencies: ["EquipeCore"]),
        .executableTarget(name: "essai", dependencies: ["EquipeCore"]),
        .testTarget(name: "EquipeCoreTests", dependencies: ["EquipeCore"]),
    ],
    swiftLanguageModes: [.v5]
)
