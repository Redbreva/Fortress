// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Fortress",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "FortressCore", targets: ["FortressCore"]),
        .executable(name: "FortressApp", targets: ["FortressApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.1.1")
    ],
    targets: [
        .target(
            name: "FortressCore",
            dependencies: [
                .product(name: "BBCHighScores", package: "BBCGameKit")
            ],
            path: "Sources/FortressCore"
        ),
        .executableTarget(
            name: "FortressApp",
            dependencies: [
                "FortressCore",
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCFrame", package: "BBCGameKit"),
                .product(name: "BBCAppShell", package: "BBCGameKit")
            ],
            path: "Sources/FortressApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("GameController"),
                .linkedFramework("CoreHaptics")
            ]
        ),
        .testTarget(
            name: "FortressCoreTests",
            dependencies: ["FortressCore"],
            path: "Tests/FortressCoreTests"
        )
    ]
)
