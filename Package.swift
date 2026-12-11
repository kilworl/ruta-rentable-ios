// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RutaCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "RutaCore", targets: ["RutaCore"])
    ],
    targets: [
        .target(
            name: "RutaCore",
            path: "Shared",
            exclude: ["RutaRentable.entitlements"],
            resources: [.process("barrios-se-fue.json")]
        ),
        .testTarget(
            name: "RutaCoreTests",
            dependencies: ["RutaCore"],
            path: "Tests/RutaCoreTests",
            resources: [.copy("Fixtures")]
        )
    ]
)
