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
    targets: [
        .target(
            name: "FortressCore",
            path: "Sources/FortressCore"
        ),
        .executableTarget(
            name: "FortressApp",
            dependencies: ["FortressCore"],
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
