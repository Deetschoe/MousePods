// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MousePods",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MousePods",
            path: "Sources/MousePods",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Combine"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Vision"),
                .linkedFramework("CoreMedia")
            ]
        )
    ]
)
