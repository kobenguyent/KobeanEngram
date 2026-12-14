// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "KobeanEngram",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "KobeanEngramCore",
            targets: ["KobeanEngramCore"]
        ),
        .executable(
            name: "KobeanEngram",
            targets: ["KobeanEngram"]
        )
    ],
    targets: [
        .target(
            name: "KobeanEngramCore",
            path: "Sources/KobeanEngramCore"
        ),
        .executableTarget(
            name: "KobeanEngram",
            dependencies: ["KobeanEngramCore"],
            path: "Sources/KobeanEngram"
        ),
        .testTarget(
            name: "KobeanEngramCoreTests",
            dependencies: ["KobeanEngramCore"],
            path: "Tests/KobeanEngramCoreTests"
        )
    ]
)
