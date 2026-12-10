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
            exclude: ["RutaRentable.entitlements"]
        ),
        .testTarget(
            name: "RutaCoreTests",
            dependencies: ["RutaCore"],
            path: "Tests/RutaCoreTests"
        )
    ]
)
