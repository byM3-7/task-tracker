// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TaskTracker",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "TaskTracker", targets: ["TaskTracker"]),
        .executable(name: "TaskTrackerChecks", targets: ["TaskTrackerChecks"]),
    ],
    targets: [
        .target(name: "TaskTrackerCore", path: "Sources/TaskTrackerCore"),
        .executableTarget(
            name: "TaskTracker",
            dependencies: ["TaskTrackerCore"],
            path: "Sources/TaskTracker"
        ),
        .executableTarget(
            name: "TaskTrackerChecks",
            dependencies: ["TaskTrackerCore"],
            path: "Sources/TaskTrackerChecks"
        ),
    ],
    swiftLanguageModes: [.v6]
)
