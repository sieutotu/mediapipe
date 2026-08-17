// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MediaPipeTasksVision",
    platforms: [
        .iOS(.v15),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "MediaPipeTasksVision",
            targets: ["MediaPipeTasksVision"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "MediaPipeTasksVision",
            path: "Frameworks/MediaPipeTasksVision.xcframework"
        ),
    ]
)
