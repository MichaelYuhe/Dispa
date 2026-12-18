// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Dispa",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "DisplayAlignCore",
            targets: ["DisplayAlignCore"]
        ),
        .executable(
            name: "Dispa",
            targets: ["Dispa"]
        )
    ],
    targets: [
        .target(
            name: "DisplayAlignCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "Dispa",
            dependencies: ["DisplayAlignCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "DisplayAlignTests",
            dependencies: ["DisplayAlignCore"]
        )
    ]
)
